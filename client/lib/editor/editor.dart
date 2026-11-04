import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/backlinks_panel.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/note_rename_events.dart';
import 'package:Cephal/utils/block_parser.dart';

import 'dart:async';

import 'package:flutter/material.dart';

class Editor extends StatefulWidget {
  final BlockNode node;

  const Editor({super.key, required this.node});

  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  /// IDs of children that existed when the editor opened.
  /// Used to detect blocks the user deleted during this session.
  late final Set<String> _initialChildIds;

  final GlobalKey<RichTextEditorState> _editorKey =
      GlobalKey<RichTextEditorState>();

  /// Idle delay after the last keystroke before the note is saved (FR-3.18).
  static const _autosaveDelay = Duration(seconds: 2);

  Timer? _autosaveTimer;

  /// Title as last saved; a change from a non-empty value is a rename (FR-5.5).
  late String _savedTitle;

  StreamSubscription<NoteRenamed>? _renameSubscription;

  /// Bumped to rebuild the backlinks panel when coming back from another note.
  int _backlinksVersion = 0;

  /// Serialises saves so autosave and navigation never write concurrently.
  Future<void> _saveQueue = Future.value();

  @override
  void initState() {
    super.initState();
    _initialChildIds = (widget.node.children ?? []).map((n) => n.id).toSet();
    _savedTitle = widget.node.blockContent.content?.trim() ?? '';
    _renameSubscription = NoteRenameEvents.stream.listen(
      (e) =>
          _editorKey.currentState?.renameLinkInBlocks(e.oldTitle, e.newTitle),
    );
  }

  /// Persists the note and all its children in a single transaction.
  /// Blocks that were deleted during this session are removed from the DB.
  Future<void> _persistNote() async {
    // Never rewrite a non-note block: its content is not a title.
    if (widget.node.type != BlockType.note) return;

    // A note nobody typed in is not worth keeping (an abandoned quick note
    // would only clutter the Inbox). A saved note that is emptied is still
    // saved: the user did that on purpose.
    if (widget.node.hasNoText &&
        await BlockDatabase.instance.getBlockById(widget.node.id) == null) {
      return;
    }

    final children = widget.node.children ?? [];
    widget.node.blockContent.content =
        children.isNotEmpty ? children.first.blockContent.content : null;

    final db = await BlockDatabase.instance.database;

    // A title change is a rename (FR-5.5): links are rewritten in the same
    // transaction as the note itself, so a crash cannot leave them stale.
    final newTitle = _title;
    final oldTitle = _savedTitle;
    final renamedFrom =
        oldTitle.isNotEmpty && newTitle.isNotEmpty && oldTitle != newTitle
            ? oldTitle
            : null;

    final removedFiles = <String>[];
    await db.transaction((txn) async {
      // 1. Upsert root note block + its content (the title).
      final noteBlock = widget.node.toBlock(parentId: widget.node.parentId);
      await BlockDatabase.instance.upsertBlock(noteBlock, txn: txn);
      await BlockContentDatabase.instance.upsertBlockContent(
        widget.node.blockContent,
        noteBlock,
        txn: txn,
      );

      // 2. Upsert every child block + its content.
      final currentChildren = widget.node.children ?? [];
      for (final childNode in currentChildren) {
        final childBlock = childNode.toBlock(parentId: widget.node.id);
        await BlockDatabase.instance.upsertBlock(childBlock, txn: txn);
        await BlockContentDatabase.instance.upsertBlockContent(
          childNode.blockContent,
          childBlock,
          txn: txn,
        );
      }

      // 3. Delete blocks that were removed during this editing session.
      final currentIds = currentChildren.map((n) => n.id).toSet();
      final deletedIds = _initialChildIds.difference(currentIds);
      for (final id in deletedIds) {
        // Remember the files of removed images / PDFs before their rows go.
        removedFiles.addAll(await AttachmentStore.referencesInSubtree(txn, id));
        await BlockDatabase.instance.deleteBlock(id, txn: txn);
      }

      // 4. Index the tags of every block (FR-6.2).
      await TagDatabase.syncTags(txn, {
        for (final child in currentChildren)
          child.id: BlockParser.extractTags(_indexedText(child)),
      });

      // 5. Index the block references (FR-5.10).
      await BlockReferenceDatabase.syncRefs(txn, {
        for (final child in currentChildren)
          child.id: BlockParser.extractBlockRefIds(_indexedText(child)),
      });

      if (renamedFrom != null) {
        await LinkDatabase.rewriteLinkText(txn, renamedFrom, newTitle);
      }

      // Refresh so a second save in the same session is also correct.
      _initialChildIds
        ..clear()
        ..addAll(currentIds);
    });

    // FR-2.12: a file nobody uses any more is deleted with its last block.
    for (final reference in removedFiles) {
      await AttachmentStore.instance.deleteIfUnreferenced(db, reference);
    }

    // An emptied title is not a rename target: keep the last real title so
    // retyping one still rewrites the links to the old name.
    if (newTitle.isNotEmpty) _savedTitle = newTitle;

    // Sync the links table for every child block outside the transaction
    // (link_database uses its own DB handle).
    final currentChildren = widget.node.children ?? [];

    // Collect all unique link titles across all blocks, resolve in one query.
    final allTitles = <String>{
      for (final child in currentChildren)
        ...BlockParser.extractLinkTitles(_indexedText(child)),
    };
    final titleToId = await LinkDatabase.instance.getNoteIdsByTitles(
      allTitles.toList(),
    );

    await LinkDatabase.instance.syncLinksForBlocks({
      for (final child in currentChildren)
        child.id:
            BlockParser.extractLinkTitles(
              _indexedText(child),
            ).map((t) => titleToId[t]).whereType<String>().toList(),
    });

    if (renamedFrom != null) {
      NoteRenameEvents.emit(NoteRenamed(renamedFrom, newTitle));
    }
  }

  /// The text of [child] that links, tags and references are read from. Code
  /// is not: `#include` or `[[1, 2]]` in it are not a tag or a link.
  String _indexedText(BlockNode child) =>
      child.type == BlockType.code ? '' : child.blockContent.content ?? '';

  Future<void> _save() {
    _autosaveTimer?.cancel();
    // A failed save must not block the ones after it.
    final run = _saveQueue.catchError((_) {}).then((_) => _persistNote()).then((
      _,
    ) {
      final editor = _editorKey.currentState;
      editor?.refreshReferenceCounts();
      editor?.indexPendingMedia();
    });
    _saveQueue = run;
    return run;
  }

  /// Restarts the idle timer; called on every text change.
  void _scheduleAutosave() {
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(_autosaveDelay, _autosave);
  }

  /// Saves silently. A title that duplicates another note is not saved here:
  /// the user is asked about it when leaving the note.
  Future<void> _autosave() async {
    if (!mounted) return;
    final title = _title;
    // Only a changed title can newly collide with another note.
    if (title.isNotEmpty && title != _savedTitle) {
      final db = await BlockDatabase.instance.database;
      final conflict = await NoteTitles.findNoteByTitle(
        db,
        title,
        excludeId: widget.node.id,
      );
      if (conflict != null) return;
    }
    try {
      await _save();
    } catch (e) {
      debugPrint('Autosave failed: $e');
    }
  }

  /// The note title as it will be saved: the first block's text, trimmed.
  String get _title {
    final children = widget.node.children ?? [];
    return (children.isNotEmpty ? children.first.blockContent.content : null)
            ?.trim() ??
        '';
  }

  /// Note titles are unique (FR-2.6). If another note already has this title,
  /// asks the user to change it or accept a suggested free title.
  /// Returns false when the user chose to keep editing.
  Future<bool> _ensureUniqueTitle() async {
    final title = _title;
    if (title.isEmpty) return true;

    final db = await BlockDatabase.instance.database;
    final conflict = await NoteTitles.findNoteByTitle(
      db,
      title,
      excludeId: widget.node.id,
    );
    if (conflict == null) return true;

    final suggestion = await NoteTitles.uniqueTitle(
      db,
      title,
      excludeId: widget.node.id,
    );
    if (!mounted) return false;

    final useSuggestion = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(AppLocalizations.of(context).titleAlreadyUsed),
            content: Text(
              AppLocalizations.of(context).titleAlreadyUsedBody(title),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(AppLocalizations.of(context).editTitle),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(AppLocalizations.of(context).renameTo(suggestion)),
              ),
            ],
          ),
    );

    if (useSuggestion == true) {
      _editorKey.currentState?.setFirstBlockText(suggestion);
      return true;
    }
    _editorKey.currentState?.focusFirstBlock();
    return false;
  }

  /// Saves the current note and opens [noteId] in a new Editor page.
  Future<void> _onNavigateToNote(String noteId) async {
    if (!await _ensureUniqueTitle()) return;
    await _save();

    final block = await BlockDatabase.instance.getBlockById(noteId);
    if (block == null || !mounted) return;

    final noteContent = await BlockContentDatabase.instance.selectBlockContent(
      noteId,
    );
    final noteNode = BlockNode.fromBlockAndContent(block, noteContent);

    final childBlocks = await BlockDatabase.instance.getBlocksByNoteId(noteId);
    final childContents = await BlockContentDatabase.instance
        .selectListBlockContent(childBlocks);
    final contentMap = {for (final c in childContents) c.blockId: c};
    noteNode.children =
        childBlocks
            .map((b) => BlockNode.fromBlockAndContent(b, contentMap[b.id]!))
            .toList();

    if (mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => Editor(node: noteNode)),
      );
      if (mounted) setState(() => _backlinksVersion++);
    }
  }

  void _onNodesUpdated(List<BlockNode> updatedNodes) {}

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _renameSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop) {
          if (!await _ensureUniqueTitle()) return;
          await _save();
          if (!context.mounted) return;
          Navigator.pop(context, widget.node);
        }
      },
      child: Scaffold(
        appBar: AppBar(),
        /*

          title: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _titleController,
                  decoration: const InputDecoration(
                    hintText: AppLocalizations.of(context).enterTitle,
                  ),
                  autofocus: true,
                  onSubmitted: (_) {
                    FocusScope.of(context).unfocus();

                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _editorKey.currentState?.focusFirstBlock();
                    });
                  },
                ),
              ),
            ],
          ),
        ),
        */
        body: Column(
          children: [
            //const Divider(height: 1),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: RichTextEditor(
                  key: _editorKey,
                  node: widget.node,
                  onNodesUpdated: _onNodesUpdated,
                  onContentChanged: _scheduleAutosave,
                  onNavigateToNote: _onNavigateToNote,
                  autofocus: widget.node.blockContent.content == null,
                ),
              ),
            ),
            BacklinksPanel(
              key: ValueKey('backlinks-${widget.node.id}-$_backlinksVersion'),
              noteId: widget.node.id,
              noteTitle: _savedTitle,
              onOpenNote: _onNavigateToNote,
            ),
          ],
        ),
      ),
    );
  }
}
