import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';

import 'package:material_ui/material_ui.dart';

/// A folder something can be moved to; [folderId] is null for the root, whose
/// [title] is empty.
class MoveTarget {
  const MoveTarget(this.folderId, this.title, this.depth);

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
    return showDialog<MoveTarget>(
      context: context,
      builder:
          (context) => SimpleDialog(
            title: Text(l10n.moveToTitle),
            children: [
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
}
