part of '../rich_text_editor.dart';

/// The note, or a part of it, as Markdown: copied, and pasted.
mixin _Markdown on _EditorBase, _Nesting {
  /// The note as Markdown, with references replaced by the text they point to.
  Future<String> markdown() async {
    final nodes = [for (final b in editorBlocks) b.node];
    final refs = <String, String?>{};
    for (final node in nodes) {
      for (final id in BlockParser.extractBlockRefIds(
        node.blockContent.content ?? '',
      )) {
        if (refs.containsKey(id)) continue;
        final local = _findEditorBlock(id);
        refs[id] =
            local != null
                ? local.text
                : (await BlockReferenceDatabase.instance.lookup(id))?.text;
      }
    }
    return MarkdownExporter.note(nodes, refs: refs);
  }

  Future<void> _copyAsMarkdown() async {
    final text = await markdown();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context).noteCopiedAsMarkdown),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// Markdown pasted into [block] becomes blocks (FR-11.3).
  ///
  /// [before] and [after] are the text on each side of what the paste
  /// replaced. In the title, the first pasted line goes into the title. In
  /// another block, the text before stays where it is and the blocks follow it;
  /// when nothing but blanks came before, the blocks take the block's place.
  /// Text that came after the cursor goes into a last paragraph.
  void _pasteMarkdown(
    EditorBlock block,
    String before,
    String pasted,
    String after,
  ) {
    if (!mounted) return;
    final index = editorBlocks.indexOf(block);
    if (index == -1) return;
    final parsed = MarkdownParser.parse(pasted);
    final items = parsed.pasteBlocks;
    if (items.isEmpty) return;
    _closeOverlays();

    var inserted = <ParsedBlock>[...items];
    // Indented list items nest under the item above them (FR-3.28).
    var parents = parsed.pasteParents;
    final tail = after.trim().isEmpty ? null : after;
    var at = index + 1;

    final children = widget.node.children!;
    BlockNode nodeFor(ParsedBlock item) {
      final id = IdFactory.generate();
      return BlockNode(
        id: id,
        parentId: widget.node.id,
        type: item.type,
        order: 0,
        blockContent: BlockContentFactory.create(
          blockId: id,
          content: item.text,
        ),
        children: [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
    }

    String oneLine(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

    EditorBlock? caretBlock;
    var caretAtStart = false;

    setState(() {
      if (index == 0) {
        // The title is one line: the first pasted line goes in it, unless the
        // text opens with code, which cannot.
        final first = inserted.first;
        if (!first.type.isVerbatim) {
          final title = oneLine('$before${first.text}');
          block.controller.value = TextEditingValue(
            text: title,
            selection: TextSelection.collapsed(offset: title.length),
          );
          inserted = inserted.sublist(1);
          parents = [
            for (final p in parents.skip(1)) p == null || p == 0 ? null : p - 1,
          ];
        } else {
          block.controller.value = TextEditingValue(
            text: before,
            selection: TextSelection.collapsed(offset: before.length),
          );
        }
      } else if (before.trim().isEmpty) {
        // Its children take its place, after what is pasted.
        _handChildrenTo(block, _parentOf(block));
        children.removeAt(index);
        editorBlocks.removeAt(index);
        at = index;
      } else {
        block.controller.value = TextEditingValue(
          text: before,
          selection: TextSelection.collapsed(offset: before.length),
        );
      }

      // Where the pasted blocks go: after the title, at the top level; in
      // place of an emptied block, where it was; after a block, as it would
      // put a new block (its first child when its children follow it).
      final base =
          index == 0
              ? widget.node.id
              : at == index
              ? _parentOf(block)
              : _newBlockParent(index);
      final fresh = [
        for (final item in inserted) nodeFor(item),
        if (tail != null) nodeFor(ParsedBlock(BlockType.paragraph, tail)),
      ];
      for (var k = 0; k < fresh.length; k++) {
        final p = k < parents.length ? parents[k] : null;
        fresh[k].parentId = p == null || p >= k ? base : fresh[p].id;
      }
      // A table pasted is a block per column, row and cell (FR-3.24).
      final placed = [
        for (final node in fresh)
          if (node.type == BlockType.table)
            ...TableTree.nodesFor(
              TableModel.parse(node.blockContent.content ?? ''),
              parentId: node.parentId!,
              tableId: node.id,
            )
          else
            node,
      ];
      for (var k = 0; k < placed.length; k++) {
        children.insert(at + k, placed[k]);
        editorBlocks.insert(at + k, _makeEditorBlock(placed[k]));
      }

      // A note must not end on a bookmark or a table: keep a line to carry
      // on writing.
      if (editorBlocks.isNotEmpty &&
          (editorBlocks.last.node.type == BlockType.webbookmark ||
              editorBlocks.last.node.type == BlockType.table ||
              editorBlocks.last.isTablePart)) {
        final next = nodeFor(ParsedBlock(BlockType.paragraph, ''));
        children.add(next);
        editorBlocks.add(_makeEditorBlock(next));
      }
      _structureChanged();

      if (tail != null) {
        caretBlock = editorBlocks[at + placed.length - 1];
        caretAtStart = true;
      } else if (fresh.isNotEmpty) {
        caretBlock = editorBlocks.lastWhere(
          (b) => fresh.any((n) => n.id == b.node.id),
        );
      } else {
        caretBlock = block;
      }
      focusedBlockIndex = editorBlocks
          .indexOf(caretBlock!)
          .clamp(0, editorBlocks.length - 1);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = caretBlock;
      if (!mounted || target == null) return;
      // A table takes the caret in its last row (FR-3.24).
      if (target.onEnterView case final enter?) {
        enter(fromBelow: true);
        _closeOverlays();
        return;
      }
      target.focusNode.requestFocus();
      target.selection = TextSelection.collapsed(
        offset: caretAtStart ? 0 : target.text.length,
      );
      // A caret that lands right after a pasted `#tag` or `[[` must not open
      // the suggestions: nothing was typed.
      _closeOverlays();
    });

    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(children));
  }
}
