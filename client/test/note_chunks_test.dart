import 'package:Cephal/semantic/note_chunks.dart';
import 'package:flutter_test/flutter_test.dart';

/// One token per word, and the start and end tokens.
Future<List<int>> words(List<String> texts) async => [
  for (final t in texts) t.split(' ').where((w) => w.isNotEmpty).length + 2,
];

NoteChunker chunker([int maxTokens = 128]) =>
    NoteChunker(count: words, maxTokens: maxTokens);

List<String> textsOf(List<NoteChunk> chunks) => [
  for (final c in chunks) c.text,
];

void main() {
  test('short blocks are packed, the title in front', () async {
    final chunks = await chunker().chunks('Courses', const [
      ChunkUnit('a', 'du lait'),
      ChunkUnit('b', 'des œufs et du pain'),
    ]);
    expect(textsOf(chunks), ['Courses › du lait des œufs et du pain']);
    expect(chunks.single.blockIds, ['a', 'b']);
  });

  test('a passage holds at most maxTokens', () async {
    // 12 tokens: start, end, "T ›", then 8 words.
    final chunks = await chunker(12).chunks('T', const [
      ChunkUnit('a', 'one two three four'),
      ChunkUnit('b', 'five six seven eight'),
      ChunkUnit('c', 'nine ten'),
    ]);
    expect(textsOf(chunks), [
      'T › one two three four five six seven eight',
      'T › nine ten',
    ]);
  });

  test('a heading starts a passage, and names the passages under it', () async {
    final chunks = await chunker(14).chunks('T', const [
      ChunkUnit('a', 'intro text here'),
      ChunkUnit('h', 'Shopping', headingLevel: 2),
      ChunkUnit('b', 'milk eggs bread butter jam'),
      ChunkUnit('c', 'apples pears plums figs kiwis'),
      ChunkUnit('f', 'Fruit', headingLevel: 3),
      ChunkUnit('d', 'cherries'),
      ChunkUnit('w', 'Work', headingLevel: 2),
      ChunkUnit('e', 'emails'),
    ]);
    expect(textsOf(chunks), [
      'T › intro text here',
      'T › Shopping milk eggs bread butter jam',
      'T › Shopping › apples pears plums figs kiwis',
      'T › Shopping › Fruit cherries',
      'T › Work emails',
    ]);
  });

  test('a long block is cut at sentence ends', () async {
    final chunks = await chunker(12).chunks('T', const [
      ChunkUnit('a', 'One two three. Four five six. Seven eight nine.'),
    ]);
    expect(textsOf(chunks), [
      'T › One two three. Four five six.',
      'T › Seven eight nine.',
    ]);
    expect(chunks.map((c) => c.blockIds), [
      ['a'],
      ['a'],
    ]);
  });

  test('a sentence longer than a passage is cut by words', () async {
    final long = List.generate(20, (i) => 'w$i').join(' ');
    final chunks = await chunker(12).chunks('T', [ChunkUnit('a', long)]);
    expect(chunks, hasLength(3));
    expect(chunks.first.text, 'T › w0 w1 w2 w3 w4 w5 w6 w7');
    expect(chunks.last.text, 'T › w16 w17 w18 w19');
  });

  test('the text of a file is cut on its own, named by the file', () async {
    final chunks = await chunker().chunks('T', const [
      ChunkUnit('a', 'before the scan'),
      ChunkUnit('pdf', 'invoice total due', source: 'bill.pdf'),
      ChunkUnit('b', 'after the scan'),
    ]);
    expect(textsOf(chunks), [
      'T › before the scan',
      'T › bill.pdf › invoice total due',
      'T › after the scan',
    ]);
    expect(chunks.map((c) => c.media), [false, true, false]);
  });

  test('blocks with nothing to read are left out; a note with a title '
      'only is its title', () async {
    expect(
      textsOf(
        await chunker().chunks('T', const [
          ChunkUnit('a', 'ok'),
          ChunkUnit('b', 'real words'),
        ]),
      ),
      ['T › real words'],
    );
    final title = await chunker().chunks('Ideas for the trip', const [
      ChunkUnit('a', '-'),
    ], titleBlockId: 't');
    expect(textsOf(title), ['Ideas for the trip']);
    expect(title.single.blockIds, ['t']);
    expect(await chunker().chunks('', const []), isEmpty);
  });

  test('without a title, no prefix', () async {
    expect(
      textsOf(await chunker().chunks('', const [ChunkUnit('a', 'some text')])),
      ['some text'],
    );
  });
}
