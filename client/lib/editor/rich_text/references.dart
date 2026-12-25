part of '../rich_text_editor.dart';

/// Block references (FR-5.13).
mixin _References on _EditorBase, _Nesting, _Tables, _Media, _Completion, _Todos, _Voice, _Folding, _Outline {
  /// Reloads how many blocks reference each block of this note.
  Future<void> refreshReferenceCounts() async {
    final counts = await BlockReferenceDatabase.instance.countsFor([
      for (final b in editorBlocks) b.node.id,
    ]);
    if (!mounted) return;
    setState(() {
      _refCounts = counts;
      for (final b in editorBlocks) {
        b.referenceCount = counts[b.node.id] ?? 0;
      }
    });
  }

  /// Lists the blocks that reference [block]; tapping one opens its note.
  Future<void> _showReferences(EditorBlock block) async {
    final references = await BlockReferenceDatabase.instance.referencesTo(
      block.node.id,
    );
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder:
          (sheet) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text(
                    AppLocalizations.of(
                      context,
                    ).referencedInBlocks(references.length),
                  ),
                ),
                for (final ref in references)
                  ListTile(
                    dense: true,
                    title: Text(
                      ref.sourceNoteTitle.isEmpty
                          ? AppLocalizations.of(context).untitled
                          : ref.sourceNoteTitle,
                    ),
                    subtitle: Text(
                      ref.content,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () {
                      Navigator.pop(sheet);
                      if (ref.sourceNoteId != widget.node.id) {
                        widget.onNavigateToNote?.call(
                          ref.sourceNoteId,
                          blockId: ref.sourceBlockId,
                        );
                      } else {
                        scrollToBlock(ref.sourceBlockId);
                      }
                    },
                  ),
              ],
            ),
          ),
    );
  }

  /// FR-5.14: deleting a referenced block asks first and says how many
  /// references will break. Returns false when the user keeps the block.
  Future<bool> _confirmDeleteReferenced(EditorBlock block) async {
    final count = await BlockReferenceDatabase.instance.countTo(block.node.id);
    if (count == 0 || !mounted) return true;
    return _askDeleteReferenced(count);
  }

  Future<bool> _askDeleteReferenced(int count) async {
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(
              AppLocalizations.of(context).deleteReferencedBlockTitle,
            ),
            content: Text(
              AppLocalizations.of(context).deleteReferencedBlockBody(count),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(AppLocalizations.of(context).cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(AppLocalizations.of(context).delete),
              ),
            ],
          ),
    );
    return ok == true;
  }
}
