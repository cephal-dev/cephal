/// A span of text matched by [BlockParser], with its offsets in the source.
class ParsedToken {
  /// Offset of the first character of the whole token (e.g. the first `[`).
  final int start;

  /// Offset just after the last character of the token.
  final int end;

  /// The meaningful part without delimiters (note title, tag, block id).
  final String value;

  const ParsedToken(this.start, this.end, this.value);

  @override
  bool operator ==(Object other) =>
      other is ParsedToken &&
      other.start == start &&
      other.end == end &&
      other.value == value;

  @override
  int get hashCode => Object.hash(start, end, value);

  @override
  String toString() => 'ParsedToken($start, $end, $value)';
}

/// Single place that knows the inline syntaxes of Cephal:
/// `[[Note Title]]`, `#tag` / `#topic/subtopic` and `((block-id))`.
class BlockParser {
  BlockParser._();

  static final _linkPattern = RegExp(r'\[\[([^\]\n]+)\]\]');

  // A tag starts at the beginning of the text or after a non-word character,
  // contains letters, digits, `_`, `-`, and `/` between segments.
  static final _tagPattern = RegExp(
    r'(?<![\w/])#([\p{L}\p{N}_-]+(?:/[\p{L}\p{N}_-]+)*)',
    unicode: true,
  );

  /// An invisible character (word joiner) put between a `#` and a word that
  /// are not a tag, in text the user did not write (a web page, FR-9.8). It
  /// is not part of any word: searches and embeddings leave it out.
  static const tagBreak = '\u2060';

  static final _blockRefPattern = RegExp(r'\(\(([A-Za-z0-9-]+)\)\)');

  /// Every `[[...]]` span in [text], in order.
  static List<ParsedToken> parseLinks(String text) =>
      _tokens(_linkPattern, text);

  /// Note titles referenced by `[[...]]` in [text], trimmed, in order, with
  /// duplicates preserved. Empty titles are skipped. A link to a heading
  /// (`[[Note#Heading]]`, FR-5.15) gives the title of its note.
  static List<String> extractLinkTitles(String text) =>
      parseLinks(text)
          .map((t) => splitLink(t.value).title)
          .where((t) => t.isNotEmpty)
          .toList();

  /// The `#` that starts the heading of a link: the last one with something
  /// other than a space on both sides, so that `C#`, `Issue #12` or
  /// `C# tips` stay plain titles.
  static final _headingMark = RegExp(r'(?<=\S)#(?=\S)');

  /// The note and the heading of the inside of a `[[...]]` (FR-5.15):
  /// `Note#Heading` gives `Note` and `Heading`, `Note` gives no heading.
  /// Both are trimmed.
  static ({String title, String? heading}) splitLink(String raw) {
    final marks = _headingMark.allMatches(raw).toList();
    if (marks.isEmpty) return (title: raw.trim(), heading: null);
    final at = marks.last.start;
    final title = raw.substring(0, at).trim();
    final heading = raw.substring(at + 1).trim();
    if (title.isEmpty || heading.isEmpty) {
      return (title: raw.trim(), heading: null);
    }
    return (title: title, heading: heading);
  }

  /// The title of the `[[...]]` span that contains [offset], or null.
  static String? linkTitleAtOffset(String text, int offset) {
    for (final token in parseLinks(text)) {
      if (offset > token.start && offset <= token.end) return token.value;
    }
    return null;
  }

  /// The `[[link]]` or `((block ref))` that ends exactly at [offset], or null
  /// (FR-5.6: Backspace right after it deletes it as a unit).
  static ParsedToken? atomEndingAt(String text, int offset) {
    for (final t in [...parseLinks(text), ...parseBlockRefs(text)]) {
      if (t.end == offset) return t;
    }
    return null;
  }

  /// The `[[link]]` or `((block ref))` that starts exactly at [offset], or null
  /// (FR-5.6: Delete right before it deletes it as a unit).
  static ParsedToken? atomStartingAt(String text, int offset) {
    for (final t in [...parseLinks(text), ...parseBlockRefs(text)]) {
      if (t.start == offset) return t;
    }
    return null;
  }

  /// The block id when the whole of [text] (ignoring spaces) is one
  /// `((block-id))`, else null. Such a block is shown as a transclusion.
  static String? wholeBlockRef(String text) {
    final trimmed = text.trim();
    final refs = parseBlockRefs(trimmed);
    return refs.length == 1 &&
            refs.single.start == 0 &&
            refs.single.end == trimmed.length
        ? refs.single.value
        : null;
  }

  /// Every `#tag` span in [text], in order. [ParsedToken.value] has no `#`.
  /// A `#` inside a `[[link]]` (e.g. `[[Note #1]]`) is not a tag.
  static List<ParsedToken> parseTags(String text) {
    final links = parseLinks(text);
    return [
      for (final token in _tokens(_tagPattern, text))
        if (!links.any((l) => token.start >= l.start && token.end <= l.end))
          token,
    ];
  }

  static final _openTagPattern = RegExp(
    r'(?<![\w/])#([\p{L}\p{N}_-]*(?:/[\p{L}\p{N}_-]*)*)$',
    unicode: true,
  );

  /// The tag being typed just before [cursor] (`#par` while typing `#partial`),
  /// or null. [ParsedToken.start] is the offset of the `#` and
  /// [ParsedToken.value] the text after it. Nothing is returned inside an
  /// unclosed `[[link`, where `[[` autocomplete takes over.
  static ParsedToken? openTagBefore(String text, int cursor) {
    if (cursor < 1 || cursor > text.length) return null;
    final before = text.substring(0, cursor);
    if (before.lastIndexOf('[[') > before.lastIndexOf(']]')) return null;
    final match = _openTagPattern.firstMatch(before);
    if (match == null) return null;
    return ParsedToken(match.start, cursor, match.group(1)!);
  }

  static final _validTag = RegExp(
    r'^[\p{L}\p{N}_-]+(?:/[\p{L}\p{N}_-]+)*$',
    unicode: true,
  );

  /// The address of a named link, `[text](https://…)` (FR-3.26), as the source
  /// of a pattern. Its parentheses go by pairs, one inside another at most, as
  /// in `…/wiki/Mercury_(planet)`: the one that ends the link has no pair.
  static const linkAddress =
      r'https?://(?:[^\s()]|\((?:[^\s()]|\([^\s()]*\))*\))+';

  /// [url] as the address of a named link: with its parentheses encoded, it
  /// leads to the same place and is read whether they go by pairs or not.
  static String encodeLinkAddress(String url) =>
      url.replaceAll('(', '%28').replaceAll(')', '%29');

  /// Whether [text] is a single http(s) URL with a host.
  static bool isUrl(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed.contains(RegExp(r'\s'))) return false;
    final uri = Uri.tryParse(trimmed);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  /// Whether [tag] (without `#`) is something the parser would recognise.
  static bool isValidTag(String tag) => _validTag.hasMatch(tag);

  /// Whether [tag] is [parent] or nested under it (`topic/sub` under `topic`).
  static bool isSameOrChildTag(String tag, String parent) =>
      tag == parent || tag.startsWith('$parent/');

  /// Renames [oldTag] to [newTag] in [text], also renaming nested tags
  /// (`#old/x` becomes `#new/x`). Tags are compared case-insensitively.
  static String renameTag(String text, String oldTag, String newTag) =>
      _rewriteTags(text, oldTag, (rest) => '#$newTag$rest');

  /// Turns `#tag` (and nested `#tag/x`) into plain text without the hash, so
  /// a sentence keeps reading correctly after the tag is deleted.
  static String removeTag(String text, String tag) =>
      _rewriteTags(text, tag, (rest) => '$tag$rest');

  static String _rewriteTags(
    String text,
    String tag,
    String Function(String rest) replacement,
  ) {
    final wanted = tag.toLowerCase();
    final buffer = StringBuffer();
    var last = 0;
    for (final token in parseTags(text)) {
      final lower = token.value.toLowerCase();
      if (!isSameOrChildTag(lower, wanted)) continue;
      buffer
        ..write(text.substring(last, token.start))
        ..write(replacement(token.value.substring(wanted.length)));
      last = token.end;
    }
    buffer.write(text.substring(last));
    return buffer.toString();
  }

  /// Distinct tags in [text], lower-cased, in order of first appearance.
  static List<String> extractTags(String text) {
    final seen = <String>{};
    return [
      for (final token in parseTags(text))
        if (seen.add(token.value.toLowerCase())) token.value.toLowerCase(),
    ];
  }

  /// Every `((block-id))` span in [text], in order.
  static List<ParsedToken> parseBlockRefs(String text) =>
      _tokens(_blockRefPattern, text);

  /// Distinct block ids referenced by `((...))` in [text].
  static List<String> extractBlockRefIds(String text) =>
      parseBlockRefs(text).map((t) => t.value).toSet().toList();

  static bool _isWordChar(String ch) =>
      RegExp(r'[\p{L}\p{N}_#/]', unicode: true).hasMatch(ch);

  /// Occurrences of [title] in [text] as plain words (FR-5.9): case-insensitive,
  /// not part of a longer word, not inside a `[[link]]`.
  static List<ParsedToken> findMentions(String text, String title) {
    final wanted = title.trim();
    if (wanted.isEmpty) return [];
    final links = parseLinks(text);
    final haystack = text.toLowerCase();
    final needle = wanted.toLowerCase();
    // Lower-casing may change the length of exotic characters; offsets would
    // then be wrong, so give up rather than rewrite the wrong text.
    if (haystack.length != text.length) return [];

    final found = <ParsedToken>[];
    var from = 0;
    while (true) {
      final i = haystack.indexOf(needle, from);
      if (i < 0) break;
      final end = i + needle.length;
      from = end;
      final before = i > 0 ? text[i - 1] : '';
      final after = end < text.length ? text[end] : '';
      if (before.isNotEmpty && _isWordChar(before)) continue;
      if (after.isNotEmpty && _isWordChar(after)) continue;
      if (links.any((l) => i < l.end && end > l.start)) continue;
      found.add(ParsedToken(i, end, text.substring(i, end)));
    }
    return found;
  }

  /// [text] with every plain mention of [noteTitle] turned into
  /// `[[noteTitle]]` (FR-5.9). The link uses the note's own spelling.
  static String linkMentions(String text, String noteTitle) {
    final buffer = StringBuffer();
    var last = 0;
    for (final m in findMentions(text, noteTitle)) {
      buffer
        ..write(text.substring(last, m.start))
        ..write('[[${noteTitle.trim()}]]');
      last = m.end;
    }
    buffer.write(text.substring(last));
    return buffer.toString();
  }

  /// Returns [text] with every `[[oldTitle]]` replaced by `[[newTitle]]`
  /// (titles compared case-insensitively, ignoring surrounding spaces). A link
  /// to a heading of the note keeps its heading: `[[Old#Plan]]` becomes
  /// `[[New#Plan]]` (FR-5.15).
  static String renameLink(String text, String oldTitle, String newTitle) {
    final old = oldTitle.trim().toLowerCase();
    return text.replaceAllMapped(_linkPattern, (m) {
      final raw = m.group(1)!;
      if (raw.trim().toLowerCase() == old) return '[[$newTitle]]';
      final (:title, :heading) = splitLink(raw);
      if (heading != null && title.toLowerCase() == old) {
        return '[[$newTitle#$heading]]';
      }
      return m[0]!;
    });
  }

  static List<ParsedToken> _tokens(RegExp pattern, String text) => [
    for (final m in pattern.allMatches(text))
      ParsedToken(m.start, m.end, m.group(1)!),
  ];
}
