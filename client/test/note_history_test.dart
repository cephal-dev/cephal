import 'package:Cephal/editor/note_history.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final _nodes = <String, BlockNode>{};

BlockNode _node(String id) => _nodes.putIfAbsent(id, () {
  final now = DateTime(2026);
  return BlockNode(
    id: id,
    parentId: 'note',
    type: BlockType.paragraph,
    order: 0,
    blockContent: BlockContent(
      id: 'c-$id',
      blockId: id,
      content: '',
      createdAt: now,
      updatedAt: now,
    ),
    children: [],
    createdAt: now,
    updatedAt: now,
  );
});

/// A note from `id:text` pairs; `id!` makes the block a heading.
NoteSnapshot _note(List<String> blocks, {String? focus, int caret = 0}) =>
    NoteSnapshot(
      [
        for (final b in blocks)
          () {
            final i = b.indexOf(':');
            var id = b.substring(0, i);
            final heading = id.endsWith('!');
            if (heading) id = id.substring(0, id.length - 1);
            return BlockSnapshot(
              _node(id),
              heading ? BlockType.heading1 : BlockType.paragraph,
              b.substring(i + 1),
            );
          }(),
      ],
      focusId: focus,
      selection: TextSelection.collapsed(offset: caret),
    );

List<String> _texts(NoteSnapshot? s) => [
  for (final b in s!.blocks) '${b.id}:${b.text}',
];

void main() {
  final t0 = DateTime(2026, 1, 1, 12);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

  setUp(_nodes.clear);

  test('typing without a pause in one block is one step', () {
    final h = NoteHistory()..reset(_note(['a:']));
    h.record(_note(['a:H']), at: at(0));
    h.record(_note(['a:He']), at: at(200));
    h.record(_note(['a:Hey']), at: at(400));
    expect(h.canUndo, isTrue);

    final back = h.undo(_note(['a:Hey']));
    expect(_texts(back), ['a:']);
    expect(h.canUndo, isFalse);
    expect(_texts(h.redo(back!)), ['a:Hey']);
  });

  test('a pause, another block or a long run of typing starts a step', () {
    final h = NoteHistory()..reset(_note(['a:', 'b:']));
    h.record(_note(['a:x', 'b:']), at: at(0));
    h.record(_note(['a:xy', 'b:']), at: at(2000)); // pause
    h.record(_note(['a:xy', 'b:z']), at: at(2100)); // other block
    var now = _note(['a:xy', 'b:z']);
    now = h.undo(now)!;
    expect(_texts(now), ['a:xy', 'b:']);
    now = h.undo(now)!;
    expect(_texts(now), ['a:x', 'b:']);
    now = h.undo(now)!;
    expect(_texts(now), ['a:', 'b:']);

    final long = NoteHistory()..reset(_note(['a:']));
    for (var i = 1; i <= 30; i++) {
      long.record(_note(['a:${'x' * i}']), at: at(i * 300));
    }
    // 9 s of typing without a pause, cut every 5 s.
    final first = long.undo(_note(['a:${'x' * 30}']))!;
    expect(first.blocks.single.text.length, greaterThan(0));
    expect(_texts(long.undo(first)), ['a:']);
  });

  test('a block added, removed or changed in type is a step of its own', () {
    final h = NoteHistory()..reset(_note(['a:one two']));
    // Enter: the block is cut and a new one follows, reported at once.
    h.record(_note(['a:one', 'b: two']), at: at(0));
    h.record(_note(['a:one', 'b!: two']), at: at(100));
    var now = _note(['a:one', 'b!: two']);
    now = h.undo(now)!;
    expect(now.blocks[1].type, BlockType.paragraph);
    now = h.undo(now)!;
    expect(_texts(now), ['a:one two']);
  });

  test('only the caret moving is no step, and a new change drops the redo', () {
    final h = NoteHistory()..reset(_note(['a:x'], focus: 'a'));
    expect(h.record(_note(['a:x'], focus: 'a', caret: 1)), isFalse);
    expect(h.canUndo, isFalse);

    h.record(_note(['a:xy'], focus: 'a', caret: 2), at: at(0));
    final back = h.undo(_note(['a:xy']))!;
    // The caret comes back where it was before the step.
    expect(back.selection!.baseOffset, 1);
    expect(h.canRedo, isTrue);
    h.record(_note(['a:xz']), at: at(5000));
    expect(h.canRedo, isFalse);
  });

  test('the oldest steps go past the limit', () {
    final h = NoteHistory(limit: 3)..reset(_note(['a:']));
    for (var i = 1; i <= 5; i++) {
      h.record(_note(['a:$i']), at: at(i * 5000));
    }
    var now = _note(['a:5']);
    var steps = 0;
    while (h.canUndo) {
      now = h.undo(now)!;
      steps++;
    }
    expect(steps, 3);
    expect(_texts(now), ['a:2']);
  });

  test('rewrite changes every kept state', () {
    final h = NoteHistory()..reset(_note(['a:see [[Old]]']));
    h.record(_note(['a:see [[Old]] now']), at: at(0));
    h.rewrite((t) => t.replaceAll('[[Old]]', '[[New]]'));
    expect(_texts(h.undo(_note(['a:see [[New]] now']))), ['a:see [[New]]']);
  });

  test('firstChange finds where the caret goes', () {
    final a = _note(['a:x', 'b:y', 'c:z']);
    expect(NoteHistory.firstChange(a, _note(['a:x', 'b:Y', 'c:z'])), 'b');
    expect(NoteHistory.firstChange(a, _note(['a:x', 'c:z'])), 'a');
    expect(NoteHistory.firstChange(a, _note(['a:x', 'b:y', 'd:', 'c:z'])), 'd');
    expect(NoteHistory.firstChange(a, _note(['a:x', 'c:z', 'b:y'])), 'c');
  });
}
