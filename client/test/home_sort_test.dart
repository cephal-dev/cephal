import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/home_sort.dart';
import 'package:flutter_test/flutter_test.dart';

BlockNode _node(
  String id,
  String title, {
  BlockType type = BlockType.note,
  double order = 0,
  int created = 0,
  int updated = 0,
  List<BlockNode>? children,
}) {
  final c = DateTime.fromMillisecondsSinceEpoch(created);
  final u = DateTime.fromMillisecondsSinceEpoch(updated);
  return BlockNode(
    id: id,
    parentId: null,
    type: type,
    order: order,
    blockContent: BlockContent(
      id: 'c-$id',
      blockId: id,
      content: title,
      createdAt: c,
      updatedAt: u,
    ),
    children: children,
    createdAt: c,
    updatedAt: u,
  );
}

List<String> _ids(List<BlockNode> nodes) => [for (final n in nodes) n.id];

void main() {
  final nodes = [
    _node('b', 'banana', order: 1, created: 30, updated: 10),
    _node('f', 'Zoo', type: BlockType.folder, order: 2, created: 5),
    _node('a', 'Éclair', order: 3, created: 10, updated: 50),
    _node('c', 'apple', order: 4, created: 20, updated: 20),
  ];

  test('manual keeps the order of the database', () {
    expect(_ids(HomeSort.manual.apply(nodes)), ['b', 'f', 'a', 'c']);
  });

  test('title: folders first, then A to Z ignoring case and accents', () {
    expect(_ids(HomeSort.title.apply(nodes)), ['f', 'c', 'b', 'a']);
  });

  test('created: newest first', () {
    expect(_ids(HomeSort.created.apply(nodes)), ['f', 'b', 'c', 'a']);
  });

  test('modified: a change in a block counts for its note', () {
    expect(_ids(HomeSort.modified.apply(nodes)), ['f', 'a', 'c', 'b']);
    final later = {'b': DateTime.fromMillisecondsSinceEpoch(100)};
    expect(_ids(HomeSort.modified.apply(nodes, modifiedAt: later)), [
      'f',
      'b',
      'a',
      'c',
    ]);
  });

  test('the children of a folder are sorted too', () {
    final folder = _node(
      'f',
      'Folder',
      type: BlockType.folder,
      children: [_node('y', 'Yes', order: 1), _node('x', 'Ant', order: 2)],
    );
    final sorted = HomeSort.title.apply([folder]);
    expect(_ids(sorted.single.children!), ['x', 'y']);
  });

  test('an untitled note goes last, ties keep the manual order', () {
    final list = [
      _node('e', '', order: 1),
      _node('s2', 'same', order: 3),
      _node('s1', 'same', order: 2),
    ];
    expect(_ids(HomeSort.title.apply(list)), ['s1', 's2', 'e']);
  });

  test('an unknown saved name falls back to manual', () {
    expect(HomeSort.fromName('nope'), HomeSort.manual);
    expect(HomeSort.fromName(null), HomeSort.manual);
    expect(HomeSort.fromName('title'), HomeSort.title);
  });
}
