part of '../rich_text_editor.dart';

/// How wide each image is shown, kept in the note.
mixin _Images on _EditorBase {
  /// The size of each image that has one (FR-3.33), and what the database
  /// has.
  final _imageWidths = <String, int?>{};
  var _imageWidthsSaved = <String, int?>{};

  /// Reads the sizes of the images; one changed here meanwhile stays.
  Future<void> _loadImageWidths() async {
    if (!mounted ||
        !editorBlocks.any((b) => b.node.type == BlockType.image)) {
      return;
    }
    try {
      final db = await BlockDatabase.instance.database;
      final rows = await db.rawQuery(
        '''
        WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
        SELECT p.block_id AS id, p.value AS value FROM note_blocks nb
        CROSS JOIN block_property p ON p.block_id = nb.id
        WHERE p.key = ?
        ''',
        [widget.node.id, BlockPropertyDatabase.keyImageWidth],
      );
      if (!mounted) return;
      final found = {
        for (final r in rows)
          r['id'] as String: ResizableImage.kept(
            int.tryParse(r['value'] as String) ?? 100,
          ),
      };
      final changed = imageWidthChanges.keys.toSet();
      if (mapEquals(found, _imageWidthsSaved)) return;
      setState(() {
        _imageWidthsSaved = found;
        _imageWidths
          ..removeWhere((id, _) => !changed.contains(id))
          ..addAll({
            for (final MapEntry(:key, :value) in found.entries)
              if (!changed.contains(key)) key: value,
          });
      });
    } catch (e) {
      debugPrint('Image sizes not read: $e');
    }
  }

  /// The sizes to write with the next save, by image; null to forget one.
  Map<String, int?> get imageWidthChanges => {
    for (final b in editorBlocks)
      if (b.node.type == BlockType.image &&
          _imageWidths[b.node.id] != _imageWidthsSaved[b.node.id])
        b.node.id: _imageWidths[b.node.id],
  };

  /// The save wrote [widths].
  void imageWidthsSaved(Map<String, int?> widths) =>
      _imageWidthsSaved = {..._imageWidthsSaved, ...widths};

  /// Draws the image [block] at [percent] of the text's width; null for all
  /// of it. Saved with the note.
  void setImageWidth(EditorBlock block, int? percent) {
    if (_imageWidths[block.node.id] == percent) return;
    setState(() => _imageWidths[block.node.id] = percent);
    widget.onContentChanged?.call();
  }
}
