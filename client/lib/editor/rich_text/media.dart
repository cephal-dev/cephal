part of '../rich_text_editor.dart';

/// What is put in a note that is not typed: images, files, photos, secrets, the
/// text of a page (FR-3.15, FR-9.8, FR-9.12).
mixin _Media on _EditorBase, _Nesting, _Tables {
  Future<void> _insertMedia(EditorBlock after, BlockType type) async {
    if (type.isSecret) return _insertSecret(after);
    if (type == BlockType.audio) {
      await VoiceNoteSheet.recordBlock(
        context,
        (wav) => insertVoiceRecording(wav, after: after),
      );
      return;
    }
    final path = await MediaPickerService().pickMedia(type);
    if (path == null || !mounted) return;
    // "File" takes anything: an image or a PDF picked there is shown as one.
    await insertFiles(
      [path],
      after: after,
      type: type == BlockType.file ? null : type,
    );
  }

  /// Puts an item of the vault, chosen or made now, in the note (FR-11.17):
  /// the block holds its id only.
  Future<void> _insertSecret(EditorBlock after) async {
    final item = await VaultPickPage.pick(context);
    if (item == null || !mounted) return;
    final id = IdFactory.generate();
    final now = DateTime.now();
    _insertBlock(
      after,
      BlockNode(
        id: id,
        parentId: widget.node.id,
        type: BlockType.vaultRef,
        order: 0,
        blockContent: BlockContentFactory.create(blockId: id, content: item),
        children: [],
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Copies the files at [paths] into the app and inserts a block for each
  /// after [after] (the block in use, else the last one): an image, a PDF or
  /// a file block (FR-9.12), unless [type] says which. A big file asks first.
  /// Used by the `/` menu and by files dropped on the note.
  Future<void> insertFiles(
    List<String> paths, {
    EditorBlock? after,
    BlockType? type,
  }) async {
    final kept = await FileAttachment.confirmLarge(context, paths);
    var anchor = after ?? _lastFocusedOrLast();
    for (final path in kept) {
      if (!mounted || anchor == null) return;
      final inserted = await _insertFile(
        anchor,
        path,
        type ?? FileKinds.blockTypeFor(path),
      );
      if (inserted != null) anchor = inserted;
    }
  }

  /// Puts the photo at [path] in the note (FR-3.15), after the block that
  /// has, or last had, the caret, and goes on writing after it; or after the
  /// photo [previous], chosen with it. Returns its block id, null when it
  /// could not be added.
  Future<String?> insertPhoto(String path, {String? previous}) async {
    final before = previous == null ? null : _findEditorBlock(previous);
    final after = before ?? _lastFocusedOrLast();
    if (after == null) return null;
    final photo = await _insertFile(after, path, BlockType.image);
    if (photo == null || !mounted) return null;
    final next = editorBlocks.indexOf(photo) + 1;
    final here =
        next < editorBlocks.length &&
                editorBlocks[next].node.type == BlockType.paragraph &&
                editorBlocks[next].text.isEmpty
            ? editorBlocks[next]
            : before == null
            ? after
            : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && editorBlocks.contains(here)) {
        here!.focusNode.requestFocus();
      }
    });
    return photo.node.id;
  }

  /// Puts the text of the image, PDF or text file [media] in the note, as
  /// paragraphs after it, or under it for an image (derived text design §1):
  /// to read it, copy it or correct it. Asks first when
  /// it makes many paragraphs. One undo step.
  Future<void> insertTextOf(EditorBlock media) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final text = await MediaIndexer.textToInsert(
      media.node.id,
      media.node.type,
      media.node.blockContent.content ?? '',
    );
    final paragraphs =
        text == null ? const <String>[] : MediaIndexer.paragraphsOf(text);
    if (!mounted) return;
    if (paragraphs.isEmpty) {
      messenger?.showSnackBar(SnackBar(content: Text(l10n.mediaTextNone)));
      return;
    }
    if (paragraphs.length > manyParagraphs) {
      final go = await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              content: Text(l10n.mediaInsertTextMany(paragraphs.length)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  key: const ValueKey('media-insert-text-confirm'),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(l10n.mediaInsertText),
                ),
              ],
            ),
      );
      if (go != true || !mounted) return;
    }
    final under = media.node.type.holdsDerivedText;
    // It came from elsewhere meanwhile.
    if (under && _hasChildren(media)) return;
    if (under) _folded.remove(media.node.id);
    _insertParagraphsAfter(media, paragraphs, under: under);
  }

  /// Reads the page of the link [bookmark] and puts its text under it
  /// (FR-9.8, derived text design §3), unfolded: the user asked for it.
  Future<void> capturePage(EditorBlock bookmark, {PageFetcher? fetcher}) async {
    final url = bookmark.node.blockContent.content?.trim() ?? '';
    if (url.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(l10n.webCaptureReading),
        duration: const Duration(minutes: 1),
      ),
    );
    final String text;
    try {
      text = PageText.markdownOf(await PageText(fetcher: fetcher).read(url));
    } catch (e) {
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            l10n.webCaptureFailed(WebCaptureActions.reason(l10n, e)),
          ),
        ),
      );
      return;
    }
    messenger?.hideCurrentSnackBar();
    if (!mounted) return;
    final index = editorBlocks.indexOf(bookmark);
    if (index == -1) return;
    final nodes = PageText.nodesUnder(bookmark.node.id, text);
    if (nodes.isEmpty) {
      messenger?.showSnackBar(SnackBar(content: Text(l10n.mediaTextNone)));
      return;
    }
    final at = _subtreeEnd(index);
    setState(() {
      _folded.remove(bookmark.node.id);
      for (var k = 0; k < nodes.length; k++) {
        widget.node.children!.insert(at + k, nodes[k]);
        editorBlocks.insert(at + k, _makeEditorBlock(nodes[k]));
      }
      _structureChanged();
    });
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  /// Beyond this many paragraphs, [insertTextOf] asks first.
  static const manyParagraphs = 100;

  /// [paragraphs] as new paragraph blocks right after [anchor], at its
  /// level, or with [under] as its last children.
  void _insertParagraphsAfter(
    EditorBlock anchor,
    List<String> paragraphs, {
    bool under = false,
  }) {
    var index = editorBlocks.indexOf(anchor);
    if (index == -1) return;
    final parent = under ? anchor.node.id : _parentOf(anchor);
    if (under) index = _subtreeEnd(index) - 1;
    final fresh = [
      for (final text in paragraphs)
        () {
          final id = IdFactory.generate();
          return BlockNode(
            id: id,
            parentId: parent,
            type: BlockType.paragraph,
            order: 0,
            blockContent: BlockContentFactory.create(
              blockId: id,
              content: text,
            ),
            children: [],
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
        }(),
    ];
    setState(() {
      for (var k = 0; k < fresh.length; k++) {
        widget.node.children!.insert(index + 1 + k, fresh[k]);
        editorBlocks.insert(index + 1 + k, _makeEditorBlock(fresh[k]));
      }
      _structureChanged();
    });
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  EditorBlock? _lastFocusedOrLast() {
    for (final b in editorBlocks) {
      if (b.focusNode.hasFocus) return tableOf(b) ?? b;
    }
    return editorBlocks.isEmpty ? null : editorBlocks.last;
  }

  Future<EditorBlock?> _insertFile(
    EditorBlock after,
    String path,
    BlockType type,
  ) async {
    final String reference;
    try {
      reference = await AttachmentStore.instance.import(path);
    } catch (e) {
      debugPrint('Adding $path failed: $e');
      return null;
    }
    if (!mounted) return null;

    final id = IdFactory.generate();
    final mediaBlock = _insertBlock(
      after,
      BlockNode(
        id: id,
        parentId: widget.node.id,
        type: type,
        order: 0,
        blockContent: BlockContentFactory.create(
          blockId: id,
          content: reference,
        ),
        children: [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    if (mediaBlock == null) return null;
    _pendingIndex.add((mediaBlock.node.id, type, reference));
    _filesToCheck.add(reference);
    return mediaBlock;
  }

  /// Inserts [node] (with the blocks of its [subtree], in document order)
  /// after [after], or in its place when it is an empty paragraph; a
  /// paragraph follows it when it ends the note, to carry on writing. For
  /// blocks without a field of their own: media, tables. [node] gets its
  /// parent and order here.
  @override
  EditorBlock? _insertBlock(
    EditorBlock after,
    BlockNode node, {
    List<BlockNode> subtree = const [],
  }) {
    // Never inside a table: after it (FR-3.24).
    after = tableOf(after) ?? after;
    final index = editorBlocks.indexOf(after);
    if (index == -1) return null;

    // An emptied text block is replaced by the media rather than left behind.
    final replace =
        index > 0 &&
        after.node.type == BlockType.paragraph &&
        after.text.trim().isEmpty;
    final at =
        replace
            ? index
            : after.node.type == BlockType.table
            ? _partsEnd(index)
            : index + 1;

    // Where the block after which it goes would put a new block (FR-3.28).
    node.parentId = replace ? _parentOf(after) : _newBlockParent(index);
    node.order = after.node.order + 1;
    final mediaBlock = _makeEditorBlock(node);

    setState(() {
      var to = at;
      if (replace) {
        // A media block holds no children: the replaced block's go up.
        _handChildrenTo(after, _parentOf(after));
        widget.node.children!.removeAt(index);
        editorBlocks.removeAt(index);
      }
      widget.node.children!.insert(to, node);
      editorBlocks.insert(to, mediaBlock);
      for (final part in subtree) {
        to++;
        widget.node.children!.insert(to, part);
        editorBlocks.insert(to, _makeEditorBlock(part));
      }
      // Keep a text block after the media to carry on writing.
      if (to == editorBlocks.length - 1) {
        final nextId = IdFactory.generate();
        final next = BlockNode(
          id: nextId,
          parentId: widget.node.id,
          type: BlockType.paragraph,
          order: node.order + 1,
          blockContent: BlockContentFactory.create(
            blockId: nextId,
            content: '',
          ),
          children: [],
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        widget.node.children!.add(next);
        editorBlocks.add(_makeEditorBlock(next));
      }
      if (subtree.isNotEmpty) _structureChanged();
    });

    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
    return mediaBlock;
  }
}
