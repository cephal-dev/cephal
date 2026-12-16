import 'package:Cephal/components/file_attachment.dart';
import 'package:Cephal/components/note_switcher.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/note_panes.dart';
import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/components/pdf_viewer_page.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/utils/one_at_a_time.dart';

import 'package:material_ui/material_ui.dart';

class NavigationService {
  final HomeStateManager stateManager;

  NavigationService(this.stateManager);

  /// Called before a note opens over the home screen: the note of the
  /// Today tab saves what was typed, so the note opened reads it (FR-14.5).
  Future<void> Function()? beforeNoteOpens;

  Future<void> navigateToEditor(
    BuildContext context,
    int order, {
    BlockNode? node,
    String? parentId,
    bool focusBody = false,
    String? scrollToBlockId,
  }) async {
    BlockNode editorNode;
    await beforeNoteOpens?.call();
    if (!context.mounted) return;

    // Only notes have an editor. Saving a media block from it would overwrite
    // its file reference with an empty content.
    if (node != null && node.type != BlockType.note) return;

    final draft =
        node == null
            ? null
            : await DailyNoteService.instance.draftNode(node.id);
    if (!context.mounted) return;
    if (node == null) {
      editorNode = BlockNode.NoteFromScratch(
        order + 1,
        parentId: parentId ?? stateManager.currentFolderId,
      );
    } else if (draft != null) {
      // A daily note not written yet (#219): its blocks are in memory.
      editorNode = draft;
    } else {
      // Load children from the DB before opening the editor.
      final childBlocks = await BlockDatabase.instance.getBlocksByNoteId(
        node.id,
      );
      final childContents = await BlockContentDatabase.instance
          .selectListBlockContent(childBlocks);
      final contentMap = {for (final c in childContents) c.blockId: c};

      node.children =
          childBlocks
              .map((b) => BlockNode.fromBlockAndContent(b, contentMap[b.id]!))
              .toList();

      editorNode = node;
    }

    await Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder:
            (_, __, ___) => Editor(
              node: editorNode,
              focusBody: focusBody,
              scrollToBlockId: scrollToBlockId,
            ),
        transitionDuration: const Duration(milliseconds: 350),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        transitionsBuilder: (_, animation, __, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(1.0, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          );
        },
      ),
    );

    await stateManager.refreshCurrentView();
  }

  /// Creates a standalone image, PDF or file block at the current level
  /// (root or inside the current folder) and saves it directly to the DB.
  /// No editor is opened — media blocks are first-class home items.
  Future<void> addMediaBlock(String filePath, BlockType fileType) async {
    // Copies the file into the app and indexes its text in the background.
    await CaptureService().addMedia(
      filePath,
      fileType,
      parentId: stateManager.currentFolderId,
    );
    await stateManager.refreshCurrentView();
  }

  /// Quick capture (FR-4.8): opens an empty note in the Inbox, whatever folder
  /// is showing, ready to type in.
  ///
  /// Ignored while a quick note is still open (or being opened), so pressing
  /// Ctrl+N twice, or inside the note it opened, does not stack another one.
  Future<void> quickNote(BuildContext context) => _quickNote.run(() async {
    final capture = CaptureService();
    final inbox = await capture.ensureInbox();
    final order = await capture.nextOrder(inbox);
    if (!context.mounted) return;
    await navigateToEditor(context, order.floor(), parentId: inbox);
  });

  final _quickNote = OneAtATime();

  /// A new note in the folder shown, ready to type its title: the tap of the
  /// add button (FR-4.5). Ignored while the one it opened is being opened, so
  /// a double tap makes one note.
  Future<void> noteHere(BuildContext context, int order) =>
      _noteHere.run(() => navigateToEditor(context, order));

  final _noteHere = OneAtATime();

  /// Opens the note of today (FR-4.11), making it (and the Journal folder) the
  /// first time, ready to write under its title. Ignored while it is being
  /// opened.
  Future<void> openDailyNote(BuildContext context) => _daily.run(() async {
    final locale = Localizations.localeOf(context).languageCode;
    final id = await DailyNoteService.instance.open(locale: locale);
    if (!context.mounted) return;
    await openNoteById(context, id, focusBody: true);
  });

  final _daily = OneAtATime();

  /// Opens the note [noteId] wherever it lives (any folder).
  Future<void> openNoteById(
    BuildContext context,
    String noteId, {
    bool focusBody = false,
  }) async {
    final block = await BlockDatabase.instance.getBlockById(noteId);
    if (!context.mounted) return;
    if (block == null) {
      // A daily note not written yet (#219).
      final draft = await DailyNoteService.instance.draftNode(noteId);
      if (draft == null || !context.mounted) return;
      return navigateToEditor(context, 0, node: draft, focusBody: focusBody);
    }
    final content = await BlockContentDatabase.instance.selectBlockContent(
      noteId,
    );
    if (!context.mounted) return;
    await navigateToEditor(
      context,
      0,
      node: BlockNode.fromBlockAndContent(block, content),
      focusBody: focusBody,
    );
  }

  /// Opens [noteId] beside the note in use (FR-4.12); from the home screen,
  /// beside the note changed last. A narrow window opens it on its own.
  Future<void> openBeside(
    BuildContext context,
    String noteId, {
    String? blockId,
  }) async {
    if (!NotePanes.fits(context)) return openNoteById(context, noteId);
    final current = OpenEditors.current;
    if (current != null) return current.openBeside(noteId, blockId: blockId);
    final db = await BlockDatabase.instance.database;
    String? recent;
    for (final n in await NoteSwitcherSearch.find(db, '')) {
      if (n.id != noteId) {
        recent = n.id;
        break;
      }
    }
    final left = recent == null ? null : await NotePanes.load(recent);
    final right = await NotePanes.load(noteId);
    if (!context.mounted || right == null) return;
    if (left == null) return openNoteById(context, noteId);
    await Navigator.push(
      context,
      NotePanes.route(left: left, right: right, rightBlockId: blockId),
    );
    await stateManager.refreshCurrentView();
  }

  Future<void> navigateToFolder(BlockNode folder) async {
    await stateManager.loadFolderContents(
      folder.id,
      folder.blockContent.content ?? 'Untitled',
    );
  }

  Future<void> navigateToNoteFromSearch(
    BuildContext context,
    SearchResult result,
  ) async {
    final note = await stateManager.nodeById(result.noteId);
    if (note == null || !context.mounted) return;
    await navigateToEditor(context, 0, node: note);
  }

  Future<void> navigateToBlockFromSearch(
    BuildContext context,
    SearchResult result,
  ) async {
    switch (result.blockType) {
      case "folder":
        await _navigateToFolderFromSearch(result.blockId);
      case "note":
        final node = await stateManager.nodeById(result.blockId);
        // A missing note would open a new empty one: do nothing instead.
        if (node == null || !context.mounted) return;
        await navigateToEditor(context, 0, node: node);
      case "document":
        _openDocumentFromSearch(context, result.blockId);
      case "file":
        final content = await BlockContentDatabase.instance.selectBlockContent(
          result.blockId,
        );
        final reference = content.content;
        if (reference == null || reference.isEmpty || !context.mounted) return;
        await FileAttachment.open(context, reference);
      case "image":
        // The image lives in a folder: show that folder (nothing to do at root).
        if (result.noteId != result.blockId) {
          _navigateToFolderFromSearch(result.noteId);
        }
      default:
        final parentNode = await stateManager.nodeById(result.noteId);
        if (parentNode == null || !context.mounted) return;
        // The block found, in view, with the caret in it on a phone.
        await navigateToEditor(
          context,
          0,
          node: parentNode,
          scrollToBlockId: result.blockId,
        );
    }
  }

  Future<void> _openDocumentFromSearch(
    BuildContext context,
    String blockId,
  ) async {
    final content = await BlockContentDatabase.instance.selectBlockContent(
      blockId,
    );
    final reference = content.content;
    if (reference == null || reference.isEmpty || !context.mounted) return;
    await PdfViewerPage.open(
      context,
      AttachmentStore.instance.resolve(reference),
      reference.split('/').last,
    );
  }

  Future<void> _navigateToFolderFromSearch(String folderId) async {
    final folder = await stateManager.nodeById(folderId);
    if (folder == null) return;

    final chain = <BlockNode>[folder];
    String? parentId = folder.parentId;
    while (parentId != null) {
      final ancestor = await stateManager.nodeById(parentId);
      if (ancestor == null) break;
      chain.insert(0, ancestor);
      parentId = ancestor.parentId;
    }

    await stateManager.loadFolderWithChain(chain);
  }
}
