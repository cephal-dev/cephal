import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/components/note_switcher.dart';
import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/refactoring_service.dart';
import 'package:provider/provider.dart';

import 'package:material_ui/material_ui.dart';

/// A folder something can be moved to; [folderId] is null for the root, whose
/// [title] is empty.
class MoveTarget {
  const MoveTarget(this.folderId, this.title, this.depth);

  /// "Into a note…": the note is picked next ([MoveDialog.pickNote]).
  static const intoNote = MoveTarget(null, '', -1);

  final String? folderId;
  final String title;
  final int depth;
}

/// "Move to…" (FR-4.3): picks the folder a tile of the home screen goes to.
class MoveDialog {
  /// The root and every folder, as a tree read top down, without [movingId]
  /// and what is under it.
  static Future<List<MoveTarget>> targets(String movingId) async {
    final found = [const MoveTarget(null, '', 0)];
    Future<void> walk(String? parentId, int depth) async {
      final blocks = await BlockDatabase.instance.listChildHomeBlocks(parentId);
      for (final block in blocks) {
        if (block.type != BlockType.folder || block.id == movingId) continue;
        final content = await BlockContentDatabase.instance.selectBlockContent(
          block.id,
        );
        found.add(MoveTarget(block.id, content.content ?? '', depth));
        await walk(block.id, depth + 1);
      }
    }

    await walk(null, 1);
    return found;
  }

  /// The folder picked for [node]; null when the dialog is closed.
  static Future<MoveTarget?> pick(BuildContext context, BlockNode node) async {
    final found = await targets(node.id);
    if (!context.mounted) return null;
    final l10n = AppLocalizations.of(context);
    final intoNote = RefactoringService.canGoIntoNote(node.type);
    return showDialog<MoveTarget>(
      context: context,
      builder:
          (context) => SimpleDialog(
            title: Text(intoNote ? l10n.moveToFolderOrNote : l10n.moveToTitle),
            children: [
              // A link or an attachment can also become a block of a note.
              if (intoNote) ...[
                SimpleDialogOption(
                  key: const ValueKey('move-into-note'),
                  onPressed: () => Navigator.pop(context, MoveTarget.intoNote),
                  child: Row(
                    children: [
                      const Icon(Icons.article_outlined, size: 20),
                      const SizedBox(width: 12),
                      Expanded(child: Text(l10n.moveIntoNote)),
                    ],
                  ),
                ),
                const Divider(),
              ],
              for (final target in found)
                SimpleDialogOption(
                  key: ValueKey('move-to-${target.folderId ?? 'root'}'),
                  // Where it already is.
                  onPressed:
                      target.folderId == node.parentId
                          ? null
                          : () => Navigator.pop(context, target),
                  child: Opacity(
                    opacity: target.folderId == node.parentId ? 0.45 : 1,
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: 20.0 * target.depth.clamp(0, 8),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            target.folderId == null
                                ? Icons.home_outlined
                                : Icons.folder_outlined,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              target.folderId == null
                                  ? l10n.notes
                                  : target.title.isEmpty
                                  ? l10n.untitled
                                  : target.title,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
    );
  }

  /// Picks a note by its title and puts [node], a link or an attachment of
  /// the home screen, at its end (FR-4.3).
  static Future<void> pickNote(BuildContext context, BlockNode node) async {
    final l10n = AppLocalizations.of(context);
    final pick = await NoteSwitcher.pick(context, hint: l10n.moveIntoNoteHint);
    if (pick == null || !context.mounted) return;
    await intoNote(context, node, pick.id);
  }

  /// Puts [node], a link or an attachment of the home screen, at the end of
  /// [noteId], where it becomes a block; the message offers an Undo
  /// (FR-10.6).
  static Future<void> intoNote(
    BuildContext context,
    BlockNode node,
    String noteId,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final manager = context.read<HomeStateManager>();
    manager.setDragging(false);
    // The refactoring works on the database: an open editor saves first.
    await OpenEditors.saveAll();
    final RefactoringResult result;
    final String title;
    try {
      result = await RefactoringService.instance.moveIntoNote(node.id, noteId);
      title =
          (await BlockContentDatabase.instance.selectBlockContent(
            noteId,
          )).content ??
          '';
    } catch (e) {
      debugPrint('Could not move ${node.id} into $noteId: $e');
      messenger.showSnackBar(SnackBar(content: Text(l10n.refactorFailed)));
      return;
    }
    await manager.refreshCurrentView();
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.refactorMoved(1, title)),
        duration: const Duration(seconds: 10),
        // With an action a bar would stay until dismissed, hours later.
        persist: false,
        action: SnackBarAction(
          label: l10n.refactorUndo,
          onPressed: () async {
            await result.undo();
            await manager.refreshCurrentView();
          },
        ),
      ),
    );
  }
}
