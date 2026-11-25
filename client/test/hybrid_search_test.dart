import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/hybrid_search.dart';
import 'package:flutter_test/flutter_test.dart';

SearchResult _hit(
  String note, {
  String block = 'b',
  String type = 'paragraph',
}) => SearchResult(
  blockId: '$note-$block',
  blockType: type,
  content: 'text of $note',
  noteId: note,
  noteTitle: 'Note $note',
);

SemanticMatch _near(String note, [double s = 0.8]) => SemanticMatch(
  noteId: note,
  noteTitle: 'Note $note',
  blockId: '$note-s',
  blockText: 'passage of $note',
  similarity: s,
);

List<String> _ids(List<HybridResult> l) => [for (final r in l) r.noteId];

void main() {
  test('a note found both ways comes first', () {
    final fused = HybridSearch.fuse(
      [_hit('a'), _hit('b'), _hit('c')],
      [_near('c'), _near('d')],
    );
    expect(_ids(fused), ['c', 'a', 'b', 'd']);
    expect(fused.first.kind, MatchKind.both);
    expect(fused.first.keyword!.blockId, 'c-b');
    expect(fused.first.semantic!.blockId, 'c-s');
    expect(fused.last.kind, MatchKind.meaning);
  });

  test('a note counts once, at the rank of its best block', () {
    final fused = HybridSearch.fuse([
      _hit('a', block: '1'),
      _hit('a', block: '2'),
      _hit('b'),
    ], const []);
    expect(_ids(fused), ['a', 'b']);
    expect(fused.first.keyword!.blockId, 'a-1');
  });

  test('at the same rank, words come before meaning', () {
    final fused = HybridSearch.fuse([_hit('a')], [_near('b')]);
    expect(_ids(fused), ['a', 'b']);
  });

  test('a tap opens the keyword hit, else the closest passage', () {
    final fused = HybridSearch.fuse([_hit('f', type: 'folder')], [_near('n')]);
    expect(fused[0].target.blockType, 'folder');
    expect(fused[1].target.blockId, 'n-s');
    expect(fused[1].target.blockType, 'paragraph');
  });

  test('late semantic results are added at the end, nothing moves', () {
    final shown = HybridSearch.wordsOnly([_hit('a'), _hit('b')]);
    final after = HybridSearch.appendLate(shown, [_near('b'), _near('z')]);
    expect(_ids(after), ['a', 'b', 'z']);
    expect(after[1].kind, MatchKind.both);
    expect(after[2].kind, MatchKind.meaning);
  });
}
