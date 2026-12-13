import 'package:Cephal/semantic/semantic_text.dart';

/// One block of a note as the chunker reads it: its text already
/// [SemanticText.prepare]d.
class ChunkUnit {
  const ChunkUnit(this.blockId, this.text, {this.headingLevel, this.source});

  final String blockId;
  final String text;

  /// 1 to 3 for a heading: it starts a chunk, and names the ones after it.
  final int? headingLevel;

  /// The file name of an image, a PDF or a file, whose [text] is the text
  /// extracted from it: it is cut on its own, named by the file.
  final String? source;

  bool get isMedia => source != null;
}

/// A passage of a note, embedded as one vector (FR-7.8).
class NoteChunk {
  const NoteChunk(this.text, this.blockIds, {this.media = false});

  /// What the model reads: "Title › Heading › " then the passage.
  final String text;

  /// The blocks it reads, in document order: a long block cut in several
  /// passages is in each.
  final List<String> blockIds;

  /// The extracted text of a media block.
  final bool media;

  @override
  String toString() => 'NoteChunk($text, $blockIds)';
}

/// Cuts a note into passages of at most [maxTokens] tokens
/// (`docs/semantic/CHUNKING.md` §6):
///
/// - consecutive blocks are packed together, so a short block is read with
///   its neighbours;
/// - the note's title and the headings above a passage are put in front of
///   it, and the title is no longer a passage of its own;
/// - a heading starts a new passage, so a change moves passage boundaries
///   only up to the next heading;
/// - a block longer than a passage is cut at sentence ends;
/// - the text of an image or a PDF is cut on its own, named by its file;
/// - no overlap: it was measured and never helped.
class NoteChunker {
  NoteChunker({required this.count, this.maxTokens = defaultMaxTokens});

  /// What the app's model reads of a text (`LocalEmbedder.maxTokens`).
  static const defaultMaxTokens = 128;

  /// The tokens the model reads for each text, its start and end tokens
  /// included.
  final Future<List<int>> Function(List<String> texts) count;

  final int maxTokens;

  static const separator = ' › ';

  /// The passages of a note titled [title] whose blocks, in document order,
  /// are [units]. A note with a title and nothing else is its title.
  Future<List<NoteChunk>> chunks(
    String title,
    List<ChunkUnit> units, {
    String? titleBlockId,
  }) async {
    final sections = _sections(title, units);
    if (sections.isEmpty) {
      if (titleBlockId == null || !SemanticText.worthEmbedding(title)) {
        return const [];
      }
      return [
        NoteChunk(title, [titleBlockId]),
      ];
    }

    final tokens = <String, int>{};
    Future<void> measure(Iterable<String> texts) async {
      final todo = {...texts}.where((t) => !tokens.containsKey(t)).toList();
      if (todo.isEmpty) return;
      final counts = await count(todo);
      for (var i = 0; i < todo.length; i++) {
        // Without the start and end tokens: what a text adds to a passage.
        tokens[todo[i]] = (counts[i] - 2).clamp(0, 1 << 30);
      }
    }

    await measure([
      for (final s in sections) ...[
        s.first,
        s.next,
        for (final u in s.units) u.text,
      ],
    ]);

    // Room for a passage's text, once the start, end and prefix are in.
    int room(String prefix) =>
        (maxTokens - 2 - tokens[prefix]!).clamp(8, 1 << 30);

    // Blocks too long for a passage, by sentences.
    final sentences = <ChunkUnit, List<String>>{};
    for (final s in sections) {
      for (final u in s.units) {
        if (tokens[u.text]! > room(s.next)) sentences[u] = _sentences(u.text);
      }
    }
    await measure([for (final l in sentences.values) ...l]);

    final out = <NoteChunk>[];
    for (final s in sections) {
      var prefix = s.first;
      final texts = <String>[];
      final ids = <String>[];
      var used = 0;
      void flush() {
        if (texts.isEmpty) return;
        out.add(
          NoteChunk('$prefix${texts.join(' ')}', [...ids], media: s.media),
        );
        texts.clear();
        ids.clear();
        used = 0;
        prefix = s.next;
      }

      void add(String blockId, String text, int size) {
        if (texts.isNotEmpty && used + size > room(prefix)) flush();
        texts.add(text);
        if (ids.isEmpty || ids.last != blockId) ids.add(blockId);
        used += size;
      }

      for (final u in s.units) {
        final parts = sentences[u];
        if (parts == null) {
          add(u.blockId, u.text, tokens[u.text]!);
          continue;
        }
        for (final sentence in parts) {
          final size = tokens[sentence]!;
          if (size <= room(s.next)) {
            add(u.blockId, sentence, size);
            continue;
          }
          // One sentence longer than a passage: cut by words.
          for (final piece in _byWords(sentence, size, room(s.next))) {
            add(u.blockId, piece.$1, piece.$2);
          }
        }
      }
      flush();
    }
    return out;
  }

  /// The note cut where a passage must start: at each heading, and around
  /// each media block.
  List<_Section> _sections(String title, List<ChunkUnit> units) {
    final path = <(int, String)>[];
    String prefixOf(Iterable<String> names) {
      final all = [if (title.isNotEmpty) title, ...names];
      return all.isEmpty ? '' : '${all.join(separator)}$separator';
    }

    String current() => prefixOf(path.map((h) => h.$2));
    final out = <_Section>[];
    _Section? open;
    for (final u in units) {
      if (!SemanticText.worthEmbedding(u.text)) continue;
      final level = u.headingLevel;
      if (u.isMedia) {
        final name = prefixOf([...path.map((h) => h.$2), u.source!]);
        out.add(_Section(name, name, media: true)..units.add(u));
        open = null;
      } else if (level != null) {
        while (path.isNotEmpty && path.last.$1 >= level) {
          path.removeLast();
        }
        final above = current();
        path.add((level, u.text));
        open = _Section(above, current())..units.add(u);
        out.add(open);
      } else {
        if (open == null) {
          final p = current();
          open = _Section(p, p);
          out.add(open);
        }
        open.units.add(u);
      }
    }
    return out;
  }

  static final _sentenceEnd = RegExp(r'(?<=[.!?…;:])\s+');

  static List<String> _sentences(String text) => [
    for (final s in text.split(_sentenceEnd))
      if (s.trim().isNotEmpty) s.trim(),
  ];

  /// [sentence], of [size] tokens, cut into pieces of about [room] tokens.
  /// The size of each piece is estimated from its share of the words.
  static List<(String, int)> _byWords(String sentence, int size, int room) {
    final words = sentence.split(' ');
    final perPiece = (words.length * room / size).floor().clamp(
      1,
      words.length,
    );
    return [
      for (var i = 0; i < words.length; i += perPiece)
        () {
          final piece = words.sublist(i, (i + perPiece).clamp(0, words.length));
          return (piece.join(' '), (size * piece.length / words.length).ceil());
        }(),
    ];
  }
}

class _Section {
  _Section(this.first, this.next, {this.media = false});

  /// The prefix of its first passage, and of the passages after it (which
  /// also name the heading the section starts with).
  final String first;
  final String next;
  final bool media;
  final List<ChunkUnit> units = [];
}
