import '../formatters/empty_backspace.dart';
import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:Cephal/utils/task_due.dart';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

class CustomTextController extends TextEditingController {
  late HeaderState headerState;

  CustomTextController(HeaderState headerState) {
    this.headerState = headerState;
    headerState.addListener(() {
      notifyListeners();
    });
  }

  /// Code blocks are shown as typed: no link, tag or reference styling.
  bool _plain = false;

  set plain(bool value) {
    if (_plain == value) return;
    _plain = value;
    notifyListeners();
  }

  /// To-do items show their `@date` in a colour of its own, red once past
  /// (FR-3.22).
  bool _styleDue = false;

  set styleDue(bool value) {
    if (_styleDue == value) return;
    _styleDue = value;
    notifyListeners();
  }

  /// Whether the field has the focus: the markers of a named link (FR-3.26)
  /// show only while its caret is inside it.
  ///
  /// Set without telling the listeners: they react to edits (the `#`, `[[`
  /// and `/` menus) and a focus change is not one. The field redraws on its
  /// own when it loses the focus, and a caret placed in it changes the
  /// selection, which redraws it too.
  bool focused = false;

  /// The insides of the links (`NoteTitles.normalize`d, `Note#Heading` for a
  /// heading link) that point to no note (FR-5.7); they are drawn differently.
  Set<String> _unresolvedLinks = {};

  set unresolvedLinks(Set<String> links) {
    if (_sameSet(_unresolvedLinks, links)) return;
    _unresolvedLinks = links;
    notifyListeners();
  }

  /// The insides of the heading links whose note exists but not the heading
  /// (FR-5.15): drawn as partly unresolved.
  Set<String> _brokenHeadingLinks = {};

  Set<String> get brokenHeadingLinks => _brokenHeadingLinks;

  Set<String> get unresolvedLinks => _unresolvedLinks;

  set brokenHeadingLinks(Set<String> links) {
    if (_sameSet(_brokenHeadingLinks, links)) return;
    _brokenHeadingLinks = links;
    notifyListeners();
  }

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  /// Occurrences of the text searched in the note (FR-3.23), drawn with a
  /// background; [_currentHighlight] is the one the find bar is on.
  List<(int, int)> _highlights = const [];
  int _currentHighlight = -1;

  /// Shows [ranges] (start, end) as found text, [current] (an index in
  /// [ranges], or -1) as the occurrence the find bar is on.
  void setHighlights(List<(int, int)> ranges, int current) {
    if (current == _currentHighlight &&
        ranges.length == _highlights.length &&
        Iterable.generate(
          ranges.length,
        ).every((i) => ranges[i] == _highlights[i])) {
      return;
    }
    _highlights = ranges;
    _currentHighlight = current;
    notifyListeners();
  }

  /// Words the spell checker does not know (FR-3.25): start, end and the word,
  /// drawn with a wavy line while the text there is still that word.
  List<(int, int, String)> _misspelled = const [];

  List<(int, int, String)> get misspelled => _misspelled;

  set misspelled(List<(int, int, String)> words) {
    if (listEquals(words, _misspelled)) return;
    _misspelled = words;
    notifyListeners();
  }

  /// The misspelled words that still stand where they were found, but the one
  /// being typed (the caret right after it).
  List<(int, int)> _currentMisspelled(String text) {
    if (_misspelled.isEmpty || _plain) return const [];
    final caret =
        focused && selection.isValid && selection.isCollapsed
            ? selection.baseOffset
            : -1;
    return [
      for (final (start, end, word) in _misspelled)
        if (end <= text.length &&
            text.substring(start, end) == word &&
            caret != end)
          (start, end),
    ];
  }

  /// The misspelled word at [offset], or null.
  (int, int, String)? misspelledAt(int offset) {
    for (final m in _misspelled) {
      final (start, end, word) = m;
      if (offset >= start &&
          offset <= end &&
          end <= text.length &&
          text.substring(start, end) == word) {
        return m;
      }
    }
    return null;
  }

  /// Returns the note title if [offset] falls inside a [[...]] span, else null.
  String? linkTitleAtOffset(int offset) {
    return BlockParser.linkTitleAtOffset(text, offset)?.trim();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    // The sentinel a block begins with on iOS while the caret is at its start
    // (#164): the styles, found words and misspelled words are placed in the
    // text without it.
    final raw = this.text;
    if (EmptyBackspace.isArmed(raw)) {
      return TextSpan(
        style: style,
        children: [
          const TextSpan(text: EmptyBackspace.sentinel),
          _spanOf(
            context,
            raw.substring(EmptyBackspace.sentinel.length),
            style,
          ),
        ],
      );
    }
    return _spanOf(context, raw, style);
  }

  TextSpan _spanOf(BuildContext context, String text, TextStyle? style) {
    final segments = _styledSegments(context, text, style);
    final misspelled = _currentMisspelled(text);
    if (_highlights.isEmpty && misspelled.isEmpty) {
      // One piece may be a link or a tag that is the whole text: its own
      // style, not the field's (#225).
      if (segments.length == 1) {
        return TextSpan(text: text, style: segments.single.$3);
      }
      return TextSpan(
        style: style,
        children: [
          for (final (start, end, s) in segments)
            TextSpan(text: text.substring(start, end), style: s),
        ],
      );
    }
    return TextSpan(
      style: style,
      children: _highlighted(context, text, segments, style, misspelled),
    );
  }

  /// [segments] cut again at the edges of the found text, which gets a
  /// background over its own style (a found link stays a link), and of the
  /// [misspelled] words, which get a wavy line (FR-3.25).
  List<InlineSpan> _highlighted(
    BuildContext context,
    String text,
    List<(int, int, TextStyle?)> segments,
    TextStyle? style, [
    List<(int, int)> misspelled = const [],
  ]) {
    final scheme = Theme.of(context).colorScheme;
    final cuts = <int>{0, text.length};
    for (final (start, end, _) in segments) {
      cuts
        ..add(start)
        ..add(end);
    }
    for (final (start, end) in [..._highlights, ...misspelled]) {
      cuts
        ..add(start.clamp(0, text.length))
        ..add(end.clamp(0, text.length));
    }
    final sorted = cuts.toList()..sort();

    // The highlight index covering [offset], or -1.
    int highlightAt(int offset) {
      for (var i = 0; i < _highlights.length; i++) {
        final (start, end) = _highlights[i];
        if (offset >= start && offset < end) return i;
      }
      return -1;
    }

    TextStyle? styleAt(int offset) {
      for (final (start, end, s) in segments) {
        if (offset >= start && offset < end) return s;
      }
      return style;
    }

    final spans = <InlineSpan>[];
    for (var i = 0; i + 1 < sorted.length; i++) {
      final start = sorted[i];
      final end = sorted[i + 1];
      if (end <= start) continue;
      var s = styleAt(start);
      if (misspelled.any((m) => start >= m.$1 && start < m.$2)) {
        final base = s ?? const TextStyle();
        s = base.copyWith(
          decoration: TextDecoration.combine([
            if (base.decoration != null) base.decoration!,
            TextDecoration.underline,
          ]),
          decorationStyle: TextDecorationStyle.wavy,
          decorationColor: scheme.error,
        );
      }
      final h = highlightAt(start);
      if (h != -1) {
        final current = h == _currentHighlight;
        s = (s ?? const TextStyle()).copyWith(
          backgroundColor: current ? scheme.primary : scheme.tertiaryContainer,
          color: current ? scheme.onPrimary : scheme.onTertiaryContainer,
        );
      }
      spans.add(TextSpan(text: text.substring(start, end), style: s));
    }
    return spans;
  }

  /// The text cut into pieces (start, end, style) that cover all of it:
  /// links, tags, references and the due date of a to-do item get their own
  /// style.
  List<(int, int, TextStyle?)> _styledSegments(
    BuildContext context,
    String text,
    TextStyle? style,
  ) {
    if (_plain) return [(0, text.length, style)];
    return _withInlineStyles(
      context,
      text,
      _tokenSegments(context, text, style),
      style,
    );
  }

  /// The links, tags, references and due date of [text], each with its style.
  List<(int, int, TextStyle?)> _tokenSegments(
    BuildContext context,
    String text,
    TextStyle? style,
  ) {
    final links = BlockParser.parseLinks(text);
    final tags = BlockParser.parseTags(text);
    final refs = BlockParser.parseBlockRefs(text);

    final due = _styleDue ? TaskDue.parse(text) : null;

    if (links.isEmpty && tags.isEmpty && refs.isEmpty && due == null) {
      return [(0, text.length, style)];
    }

    // Recognizers are NOT used here — editable TextFields assert that
    // TapGestureRecognizer is only valid on readOnly fields.
    // Link taps are handled via TextField.onTap in RichTextEditor.
    final scheme = Theme.of(context).colorScheme;
    final linkStyle = (style ?? const TextStyle()).copyWith(
      color: scheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: scheme.primary,
    );
    final unresolvedStyle = linkStyle.copyWith(
      color: scheme.error,
      decorationColor: scheme.error,
      decorationStyle: TextDecorationStyle.dashed,
    );
    final brokenHeadingStyle = linkStyle.copyWith(
      decorationColor: scheme.error,
      decorationStyle: TextDecorationStyle.dashed,
    );
    final refStyle = (style ?? const TextStyle()).copyWith(
      color: scheme.tertiary,
      fontStyle: FontStyle.italic,
    );
    final tagStyle = (style ?? const TextStyle()).copyWith(
      color: scheme.tertiary,
    );

    // Tags inside links are already excluded by the parser, so the two kinds
    // of span never overlap.
    final styled = <(ParsedToken, TextStyle)>[
      for (final t in links)
        (
          t,
          _unresolvedLinks.contains(NoteTitles.normalize(t.value))
              ? unresolvedStyle
              : _brokenHeadingLinks.contains(NoteTitles.normalize(t.value))
              ? brokenHeadingStyle
              : linkStyle,
        ),
      for (final t in tags) (t, tagStyle),
      // A reference inside a sentence stays visible as such; a block that is
      // only a reference is drawn as a card instead.
      for (final t in refs) (t, refStyle),
      if (due != null)
        (
          ParsedToken(due.start, due.end, text.substring(due.start, due.end)),
          (style ?? const TextStyle()).copyWith(
            color: due.isOverdue() ? scheme.error : scheme.secondary,
            fontWeight: FontWeight.w600,
          ),
        ),
    ]..sort((a, b) => a.$1.start.compareTo(b.$1.start));

    final segments = <(int, int, TextStyle?)>[];
    int lastEnd = 0;

    for (final (token, tokenStyle) in styled) {
      if (token.start > lastEnd) segments.add((lastEnd, token.start, style));
      segments.add((token.start, token.end, tokenStyle));
      lastEnd = token.end;
    }

    if (lastEnd < text.length) segments.add((lastEnd, text.length, style));
    return segments;
  }

  /// [segments] cut again at the edges of the bold, italic and code runs
  /// (FR-3.13), strikethrough, highlight and named links (FR-3.26), which add
  /// their style over the link or tag style. Markers are kept and drawn
  /// faint. Inside code, links and tags are plain text. A named link shows
  /// only its text: its `[` and `](url)` are drawn too small to see, unless
  /// the caret is inside it.
  List<(int, int, TextStyle?)> _withInlineStyles(
    BuildContext context,
    String text,
    List<(int, int, TextStyle?)> segments,
    TextStyle? style,
  ) {
    final spans = InlineStyles.parse(text);
    if (spans.isEmpty) return segments;
    final scheme = Theme.of(context).colorScheme;

    final cuts = <int>{0, text.length};
    for (final (start, end, _) in segments) {
      cuts
        ..add(start)
        ..add(end);
    }
    for (final s in spans) {
      cuts.addAll([s.start, s.contentStart, s.contentEnd, s.end]);
    }
    final sorted =
        cuts.where((c) => c >= 0 && c <= text.length).toList()..sort();

    TextStyle? tokenStyleAt(int offset) {
      for (final (start, end, s) in segments) {
        if (offset >= start && offset < end) return s;
      }
      return style;
    }

    final selection = this.selection;
    bool caretIn(InlineStyleSpan s) =>
        focused &&
        selection.isValid &&
        selection.start < s.end &&
        selection.end > s.start;
    final linkStyle = (style ?? const TextStyle()).copyWith(
      color: scheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: scheme.primary,
    );
    const hidden = TextStyle(
      fontSize: 0.01,
      letterSpacing: 0,
      color: Color(0x00000000),
    );

    final result = <(int, int, TextStyle?)>[];
    for (var i = 0; i + 1 < sorted.length; i++) {
      final start = sorted[i];
      final end = sorted[i + 1];
      if (end <= start) continue;

      var marker = false;
      var hide = false;
      var bold = false;
      var italic = false;
      var code = false;
      var strike = false;
      var highlight = false;
      var link = false;
      for (final s in spans) {
        if (s.isMarker(start)) {
          marker = true;
          if (s.isLink && !caretIn(s)) hide = true;
        }
        if (s.isContent(start)) {
          bold |= s.bold;
          italic |= s.italic;
          code |= s.code;
          strike |= s.strike;
          highlight |= s.highlight;
          link |= s.isLink;
        }
      }
      if (hide) {
        result.add((start, end, (style ?? const TextStyle()).merge(hidden)));
        continue;
      }

      var s =
          (code ? style : (link ? linkStyle : tokenStyleAt(start))) ??
          const TextStyle();
      if (bold) s = s.copyWith(fontWeight: FontWeight.w700);
      if (italic) s = s.copyWith(fontStyle: FontStyle.italic);
      if (strike) {
        s = s.copyWith(
          decoration: TextDecoration.combine([
            if (s.decoration != null) s.decoration!,
            TextDecoration.lineThrough,
          ]),
        );
      }
      if (highlight) {
        s = s.copyWith(
          backgroundColor: scheme.secondaryContainer,
          color: scheme.onSecondaryContainer,
        );
      }
      if (code) {
        s = s.copyWith(
          fontFamily: 'monospace',
          fontFamilyFallback: const ['Menlo', 'Consolas', 'Courier'],
          backgroundColor: scheme.surfaceContainerHighest,
        );
      }
      if (marker) s = s.copyWith(color: scheme.outline);
      result.add((start, end, s));
    }
    return result;
  }
}
