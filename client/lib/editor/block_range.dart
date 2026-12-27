import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/table_tree.dart';
import 'package:Cephal/utils/markdown_parser.dart';

import 'package:material_ui/material_ui.dart';

/// A selection of text that goes over several blocks (FR-3.34).
///
/// Every block has a text field of its own, and a field's selection never
/// leaves it. This one is kept beside them: from a place in the text of a
/// block, the [anchor], to a place in another block, the [extent]. A selection
/// inside one block stays the field's own.
///
/// What it covers is told to the blocks ([EditorBlock.rangePart]), which draw
/// it without the note being built again.
class BlockRange extends ChangeNotifier {
  BlockRange({
    required this.blocks,
    required this.isHidden,
    required this.isWhole,
    required this.foldEnd,
  });

  /// The note's blocks, in document order.
  final List<EditorBlock> Function() blocks;

  /// Whether a block is not drawn as a row of the note.
  final bool Function(EditorBlock block) isHidden;

  /// Whether a block is selected whole or not at all: it has no text of its
  /// own to select in (an image, a table, a query, a transclusion).
  final bool Function(EditorBlock block) isWhole;

  /// The index after what the folded block at an index hides.
  final int Function(int index) foldEnd;

  EditorBlock? _anchor;
  EditorBlock? _extent;
  int _anchorOffset = 0;
  int _extentOffset = 0;

  bool get active => _anchor != null;
  EditorBlock? get anchor => _anchor;
  EditorBlock? get extent => _extent;
  int get anchorOffset => _anchorOffset;
  int get extentOffset => _extentOffset;

  /// The blocks told of their part, to tell them when it goes.
  Set<EditorBlock> _told = {};

  void set(EditorBlock anchor, int from, EditorBlock extent, int to) {
    _anchor = anchor;
    _anchorOffset = from;
    _extent = extent;
    _extentOffset = to;
    _tell();
  }

  void clear() {
    if (!active) return;
    _anchor = null;
    _extent = null;
    _tell();
  }

  void _tell() {
    final now = <EditorBlock>{};
    for (final p in parts) {
      if (p.hidden) continue;
      p.block.rangePart.value = TextRange(start: p.start, end: p.end);
      now.add(p.block);
    }
    for (final b in _told.difference(now)) {
      b.rangePart.value = null;
    }
    _told = now;
    notifyListeners();
  }

  /// What is selected, in document order; empty when nothing is, or when an
  /// end is no longer in the note.
  ///
  /// What a fold hides goes with the folded block when that one is selected
  /// whole, as do a table's cells and the recordings of a dictation. Ticked
  /// to-dos hidden by their list's filter (FR-3.32) are left out: nothing
  /// shows that they are there.
  List<RangePart> get parts {
    final anchor = _anchor, extent = _extent;
    if (anchor == null || extent == null) return const [];
    final all = blocks();
    final a = all.indexOf(anchor), e = all.indexOf(extent);
    if (a < 0 || e < 0) return const [];
    final down = a < e;
    final from = down ? a : e, to = down ? e : a;
    final fromOffset = down ? _anchorOffset : _extentOffset;
    final toOffset = down ? _extentOffset : _anchorOffset;

    final result = <RangePart>[];
    final whole = <String>{};
    var hiddenUntil = -1;
    for (var i = from; i <= to; i++) {
      final b = all[i];
      if (b.node.type == BlockType.todoList) continue;
      if (isHidden(b) && i != from && i != to) {
        final parent = b.node.parentId;
        if (i < hiddenUntil ||
            ((b.isTablePart || b.node.type == BlockType.audio) &&
                whole.contains(parent))) {
          whole.add(b.node.id);
          result.add(RangePart(b, 0, b.text.length, whole: true, hidden: true));
        }
        continue;
      }
      final length = b.text.length;
      final atom = isWhole(b);
      final start = i == from && !atom ? fromOffset.clamp(0, length) : 0;
      final end = i == to && !atom ? toOffset.clamp(start, length) : length;
      final all_ = atom || (start == 0 && end == length);
      result.add(RangePart(b, start, end, whole: all_, atom: atom));
      if (all_) {
        whole.add(b.node.id);
        if (b.folded) hiddenUntil = foldEnd(i);
      }
    }
    return result;
  }
}

/// What a [BlockRange] takes of one block.
class RangePart {
  const RangePart(
    this.block,
    this.start,
    this.end, {
    required this.whole,
    this.atom = false,
    this.hidden = false,
  });

  final EditorBlock block;
  final int start;
  final int end;

  /// All of the block is selected.
  final bool whole;

  /// It has no text to select in: it is selected whole or not at all.
  final bool atom;

  /// It is not drawn: it goes with the block that hides it.
  final bool hidden;

  bool get isText => !atom && !hidden;
}

/// The last text copied over several blocks, kept as blocks: pasted in Cephal,
/// it comes back with its images, tables and nesting, and its two ends join
/// the text around the caret, which the Markdown of the clipboard cannot tell.
class RangeCopy {
  RangeCopy({
    required this.markdown,
    required this.items,
    required this.parents,
    required this.joinFirst,
    required this.joinLast,
  });

  /// What was put on the clipboard: the copy holds only as long as that is
  /// still what is pasted.
  final String markdown;
  final List<ParsedBlock> items;

  /// The index in [items] of the block each one is nested under, or null.
  final List<int?> parents;

  /// The first block was selected from inside its text, the last one up to
  /// inside its text: a part of a block joins the text it is pasted in.
  final bool joinFirst;
  final bool joinLast;

  static RangeCopy? last;

  static RangeCopy? matching(String pasted) {
    final copy = last;
    return copy != null && _same(copy.markdown) == _same(pasted) ? copy : null;
  }

  static String _same(String s) => s.replaceAll('\r\n', '\n').trim();

  /// [nodes], in document order, as blocks to paste.
  static ({List<ParsedBlock> items, List<int?> parents}) itemsOf(
    List<BlockNode> nodes,
  ) {
    final items = <ParsedBlock>[];
    final parents = <int?>[];
    // Where each block is in [items]; for a list of to-dos, which is made
    // again by the editor (FR-3.32), where the block it is under is.
    final at = <String, int?>{};
    for (final node in nodes) {
      final parent = at[node.parentId];
      if (node.type.isTablePart) continue;
      if (node.type == BlockType.todoList) {
        at[node.id] = parent;
        continue;
      }
      at[node.id] = items.length;
      parents.add(parent);
      items.add(
        ParsedBlock(
          node.type,
          node.type == BlockType.table
              ? TableGrid.ofNodes(node, nodes).toModel((n) => n).toMarkdown()
              : node.blockContent.content ?? '',
        ),
      );
    }
    return (items: items, parents: parents);
  }
}
