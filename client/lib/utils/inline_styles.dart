import 'package:Cephal/utils/block_parser.dart';

import 'package:flutter/services.dart';

/// A run of styled text: `**bold**`, `*italic*`, `***both***`, `` `code` ``
/// (FR-3.13), `~~strikethrough~~`, `==highlight==` or a named link
/// `[text](https://…)` (FR-3.26). [start] and [end] cover the markers too;
/// the text between [contentStart] and [contentEnd] is the styled part.
class InlineStyleSpan {
  const InlineStyleSpan({
    required this.start,
    required this.end,
    required this.markerLength,
    int? closeLength,
    this.bold = false,
    this.italic = false,
    this.code = false,
    this.strike = false,
    this.highlight = false,
    this.url,
  }) : closeLength = closeLength ?? markerLength;

  final int start;
  final int end;

  /// How many characters the opening marker takes (1 for `*`, `` ` `` and
  /// `[`, 2 for `**`, `~~` and `==`, 3 for `***`).
  final int markerLength;

  /// How many characters the closing marker takes: the same as the opening
  /// one, except for a named link, whose `](url)` closes it.
  final int closeLength;

  final bool bold;
  final bool italic;
  final bool code;
  final bool strike;
  final bool highlight;

  /// The address of a named link, null for every other style.
  final String? url;

  bool get isLink => url != null;

  int get contentStart => start + markerLength;
  int get contentEnd => end - closeLength;

  /// Whether [offset] is in one of the two markers.
  bool isMarker(int offset) =>
      (offset >= start && offset < contentStart) ||
      (offset >= contentEnd && offset < end);

  /// Whether [offset] is in the styled text between the markers.
  bool isContent(int offset) => offset >= contentStart && offset < contentEnd;

  @override
  String toString() =>
      'InlineStyleSpan($start, $end, '
      '${[if (bold) 'bold', if (italic) 'italic', if (code) 'code', if (strike) 'strike', if (highlight) 'highlight', if (url != null) 'link'].join('+')})';
}

/// The inline Markdown styles of a block (FR-3.13). The text stays as typed:
/// the markers are kept, so export, copy and import need nothing, and the
/// editor only draws them.
class InlineStyles {
  InlineStyles._();

  /// Stands for characters already taken by a code span or by markers, so the
  /// next pass neither matches them nor stops on them. Not a space, not `*`.
  static const _taken = '\u0001';

  static final _code = RegExp(r'`([^`\n]+)`');
  // `[text](https://…)`, not an image (`![…]`) nor inside `[[…]]`.
  static final _namedLink = RegExp(
    r'(?<![!\[])\[([^\[\]\n]+)\]\(('
    '${BlockParser.linkAddress}'
    r')\)',
  );
  static final _strike = RegExp(r'~~(?![\s~])(.+?)(?<![\s~])~~');
  static final _highlight = RegExp(r'==(?![\s=])(.+?)(?<![\s=])==');
  static final _boldItalic = RegExp(r'\*\*\*(?![\s*])(.+?)(?<![\s*])\*\*\*');
  static final _bold = RegExp(r'\*\*(?!\s)(.+?)(?<!\s)\*\*');
  // A single star touching a letter on its outer side is not a marker, so
  // `2*3*4` or `file*name*` stay as typed.
  static final _italic = RegExp(
    r'(?<![*\p{L}\p{N}])\*(?![\s*])(.+?)(?<![\s*])\*(?![*\p{L}\p{N}])',
    unicode: true,
  );

  /// The styled runs of [text], in the order they start. Code comes first and
  /// nothing inside it is styled; bold and italic can nest.
  static List<InlineStyleSpan> parse(String text) {
    if (!text.contains('*') &&
        !text.contains('`') &&
        !text.contains('~~') &&
        !text.contains('==') &&
        !text.contains('](')) {
      return const [];
    }
    final spans = <InlineStyleSpan>[];
    var masked = text;

    String mask(String s, int start, int end) =>
        s.replaceRange(start, end, _taken * (end - start));

    for (final m in _code.allMatches(masked)) {
      spans.add(
        InlineStyleSpan(
          start: m.start,
          end: m.end,
          markerLength: 1,
          code: true,
        ),
      );
    }
    for (final s in spans) {
      masked = mask(masked, s.start, s.end);
    }

    // A named link: its text can hold other styles, its address none.
    final links = [
      for (final m in _namedLink.allMatches(masked))
        InlineStyleSpan(
          start: m.start,
          end: m.end,
          markerLength: 1,
          closeLength: m.end - m.start - 1 - m.group(1)!.length,
          url: m.group(2),
        ),
    ];
    for (final s in links) {
      masked = mask(masked, s.start, s.contentStart);
      masked = mask(masked, s.contentEnd, s.end);
    }
    spans.addAll(links);

    void pass(
      RegExp pattern,
      int marker, {
      bool bold = false,
      bool italic = false,
      bool strike = false,
      bool highlight = false,
    }) {
      final found = [
        for (final m in pattern.allMatches(masked))
          InlineStyleSpan(
            start: m.start,
            end: m.end,
            markerLength: marker,
            bold: bold,
            italic: italic,
            strike: strike,
            highlight: highlight,
          ),
      ];
      // Only the markers are taken: a style can sit inside another.
      for (final s in found) {
        masked = mask(masked, s.start, s.contentStart);
        masked = mask(masked, s.contentEnd, s.end);
      }
      spans.addAll(found);
    }

    pass(_strike, 2, strike: true);
    pass(_highlight, 2, highlight: true);
    pass(_boldItalic, 3, bold: true, italic: true);
    pass(_bold, 2, bold: true);
    pass(_italic, 1, italic: true);

    spans.sort((a, b) => a.start.compareTo(b.start));
    return spans;
  }

  /// [text] without its markers, as it reads: `**Plan** [doc](https://x)`
  /// gives `Plan doc`. Used where a heading is shown or compared (FR-4.13,
  /// FR-5.15).
  static String plain(String text) {
    final spans = parse(text);
    if (spans.isEmpty) return text;
    final buffer = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      if (spans.any((s) => s.isMarker(i))) continue;
      buffer.write(text[i]);
    }
    return buffer.toString();
  }

  static const bold = '**';
  static const italic = '*';
  static const code = '`';
  static const strike = '~~';
  static const highlight = '==';

  /// The address of the named link [offset] is in (its text or its markers),
  /// or null.
  static String? linkAt(String text, int offset) {
    for (final s in parse(text)) {
      if (s.isLink && offset >= s.start && offset < s.end) return s.url;
    }
    return null;
  }

  static final _url = RegExp(r'^https?://[^\s\[\]]+$');

  /// A named link `[selected](url)` when [pasted] is a lone web address
  /// pasted over [selected] text of one line (FR-3.26), else null.
  static String? namedLinkFor(String selected, String pasted) {
    final url = pasted.trim();
    if (!_url.hasMatch(url)) return null;
    if (selected.trim().isEmpty ||
        selected.contains('\n') ||
        selected.contains('[') ||
        selected.contains(']') ||
        _url.hasMatch(selected.trim())) {
      return null;
    }
    return '[$selected](${BlockParser.encodeLinkAddress(url)})';
  }

  /// Puts [marker] around the selection of [value], or takes it away when the
  /// selection is already inside that style. With no selection, a pair of
  /// markers is inserted and the caret goes between them.
  static TextEditingValue toggle(TextEditingValue value, String marker) {
    final text = value.text;
    final selection = value.selection;
    if (!selection.isValid) return value;
    final start = selection.start;
    final end = selection.end;
    final m = marker.length;

    if (_isWrapped(text, start, end, marker)) {
      final unwrapped = text
          .replaceRange(end, end + m, '')
          .replaceRange(start - m, start, '');
      return TextEditingValue(
        text: unwrapped,
        selection: TextSelection(baseOffset: start - m, extentOffset: end - m),
      );
    }

    final wrapped = text.replaceRange(
      start,
      end,
      '$marker${text.substring(start, end)}$marker',
    );
    return TextEditingValue(
      text: wrapped,
      selection: TextSelection(baseOffset: start + m, extentOffset: end + m),
    );
  }

  /// The part of [text] from [start] to [end], with the styles it cuts
  /// through opened and closed again: the end of `**bold words**` is
  /// `**words**`, not `words**` (FR-3.34). Markers left with nothing between
  /// them go.
  static String slice(String text, int start, int end) {
    if (start <= 0 && end >= text.length) return text;
    final spans = parse(text);
    // Never inside a marker: the edge goes to where its style starts or ends.
    for (final s in spans) {
      if (start > s.start && start < s.contentStart) start = s.contentStart;
      if (start >= s.contentEnd && start < s.end) start = s.end;
      if (end > s.start && end <= s.contentStart) end = s.start;
      if (end > s.contentEnd && end < s.end) end = s.contentEnd;
    }
    if (start >= end) return '';
    final open =
        spans
            .where((s) => s.contentStart <= start && start < s.contentEnd)
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    final close =
        spans.where((s) => s.contentStart < end && end <= s.contentEnd).toList()
          ..sort((a, b) => a.end.compareTo(b.end));
    return [
      for (final s in open) text.substring(s.start, s.contentStart),
      text.substring(start, end),
      for (final s in close) text.substring(s.contentEnd, s.end),
    ].join();
  }

  /// Whether the text from [start] to [end] sits right between two [marker].
  /// Stars are counted as a run, so that italic inside `**bold**` is not read
  /// as a match: a run of 1 or 3 holds italic, a run of 2 or 3 holds bold.
  static bool _isWrapped(String text, int start, int end, String marker) {
    if (marker != bold && marker != italic) {
      final m = marker.length;
      return end > start &&
          start >= m &&
          end + m <= text.length &&
          text.substring(start - m, start) == marker &&
          text.substring(end, end + m) == marker;
    }
    var before = 0;
    while (start - before - 1 >= 0 && text[start - before - 1] == '*') {
      before++;
    }
    var after = 0;
    while (end + after < text.length && text[end + after] == '*') {
      after++;
    }
    final run = before < after ? before : after;
    return marker == bold ? run == 2 || run == 3 : run == 1 || run == 3;
  }
}
