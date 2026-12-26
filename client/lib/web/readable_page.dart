import 'dart:convert';
import 'dart:math' as math;

import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/web/page_syntax.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

/// The readable part of a web page (FR-9.8): its title and metadata, and its
/// article as Markdown, one block per line, ready for `MarkdownImporter`.
///
/// The article is found as Mozilla's Readability does it, in a smaller form:
/// menus, footers, comments and the like are dropped, each paragraph scores
/// its parent and grandparent by its length and its commas, a node scores
/// less the more of its text is links, and the best node is kept with the
/// siblings that score near it.
class ReadablePage {
  ReadablePage({
    required this.url,
    required this.title,
    this.siteName,
    this.description,
    this.author,
    this.published,
    required this.markdown,
  });

  /// The address of the page, after redirects.
  final Uri url;

  /// The page's title as a note's title ([PageSyntax.title]), never empty:
  /// the host when the page has none.
  final String title;

  final String? siteName;
  final String? description;
  final String? author;

  /// The publication date the page gives, as written (often ISO 8601).
  final String? published;

  /// The article as Markdown, without the title; empty when none was found.
  /// Its text holds no link to a note, reference or tag ([PageSyntax.plain]).
  final String markdown;

  /// Whether an article was found, rather than the description alone.
  bool get hasArticle => markdown.trim().isNotEmpty;

  // ---------------------------------------------------------------------------
  // Decoding
  // ---------------------------------------------------------------------------

  /// The text of an HTML body in [bytes]: the charset of the Content-Type
  /// header, else of a `<meta>` in its first bytes, else UTF-8. Bytes that do
  /// not decode are replaced rather than refused.
  static String decode(List<int> bytes, {String? contentType}) {
    var charset = _charsetIn(contentType ?? '');
    if (charset == null) {
      final head = latin1.decode(
        bytes.sublist(0, math.min(bytes.length, 4096)),
      );
      charset =
          RegExp(
            r'''<meta[^>]+charset\s*=\s*["']?\s*([\w-]+)''',
            caseSensitive: false,
          ).firstMatch(head)?.group(1)?.toLowerCase();
    }
    switch (charset) {
      case 'iso-8859-1' || 'latin1' || 'latin-1' || 'windows-1252' || 'cp1252':
      case 'iso-8859-15' || 'us-ascii' || 'ascii':
        return latin1.decode(bytes, allowInvalid: true);
      default:
        return utf8.decode(bytes, allowMalformed: true);
    }
  }

  static String? _charsetIn(String contentType) =>
      RegExp(
        r'''charset\s*=\s*["']?([\w-]+)''',
        caseSensitive: false,
      ).firstMatch(contentType)?.group(1)?.toLowerCase();

  // ---------------------------------------------------------------------------
  // Parsing
  // ---------------------------------------------------------------------------

  /// Reads the page [source] found at [url].
  static ReadablePage parse(String source, Uri url) {
    final doc = html.parse(source);
    String? meta(List<String> names) {
      for (final name in names) {
        for (final m in doc.getElementsByTagName('meta')) {
          final key = m.attributes['property'] ?? m.attributes['name'];
          if (key?.toLowerCase() != name) continue;
          final value = _clean(m.attributes['content'] ?? '');
          if (value.isNotEmpty) return value;
        }
      }
      return null;
    }

    final siteName = meta(['og:site_name', 'application-name']);
    var title = meta(['og:title', 'twitter:title']);
    title ??= _documentTitle(doc, siteName);
    title ??= _clean(doc.querySelector('h1')?.text ?? '');
    final noteTitle = PageSyntax.title(title);

    final page = ReadablePage(
      url: url,
      title: noteTitle.isEmpty ? url.host : noteTitle,
      siteName: siteName,
      description: meta([
        'og:description',
        'description',
        'twitter:description',
      ]),
      author: meta(['author', 'article:author', 'parsely-author']),
      published: meta([
        'article:published_time',
        'datepublished',
        'date',
        'dc.date',
      ]),
      markdown: '',
    );
    final body = doc.body;
    if (body == null) return page;
    final article = _Extractor(url, title).run(body);
    return ReadablePage(
      url: url,
      title: page.title,
      siteName: page.siteName,
      description: page.description,
      author: page.author,
      published: page.published,
      markdown: article,
    );
  }

  /// The `<title>` without the site's name after a separator.
  static String? _documentTitle(Document doc, String? siteName) {
    var t = _clean(doc.querySelector('title')?.text ?? '');
    if (t.isEmpty) return null;
    final parts = t.split(RegExp(r'\s+[|–—·»]\s+|\s+-\s+'));
    if (parts.length > 1) {
      final first = parts.first.trim();
      final last = parts.last.trim();
      final site = siteName?.toLowerCase();
      if (site != null && last.toLowerCase() == site) {
        t = parts.sublist(0, parts.length - 1).join(' – ');
      } else if (site != null && first.toLowerCase() == site) {
        t = parts.sublist(1).join(' – ');
      } else if (first.split(' ').length >= 3) {
        t = first;
      }
    }
    return t;
  }

  /// [s] with its runs of white space made one space.
  static String _clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Finds the article of a page's body and writes it as Markdown.
class _Extractor {
  _Extractor(this.base, this.title);

  final Uri base;
  final String title;

  static const _dropped = {
    'script',
    'style',
    'noscript',
    'template',
    'iframe',
    'object',
    'embed',
    'svg',
    'canvas',
    'form',
    'button',
    'input',
    'select',
    'textarea',
    'nav',
    'aside',
    'footer',
    'dialog',
    'menu',
  };

  static final _unlikely = RegExp(
    r'-ad-|ai2html|banner|breadcrumb|combx|comment|community|cover-wrap|'
    r'disqus|extra|footer|gdpr|header|legends|menu|related|remark|replies|'
    r'rss|shoutbox|sidebar|skyscraper|social|sponsor|supplemental|ad-break|'
    r'agegate|pagination|pager|popup|yom-remote|newsletter|subscribe|'
    r'cookie|consent|share|sharing|promo|paywall|modal|signup|outbrain|taboola',
    caseSensitive: false,
  );
  static final _maybe = RegExp(
    r'and|article|body|column|content|main|shadow|story|entry|post|text',
    caseSensitive: false,
  );
  static final _positive = RegExp(
    r'article|body|content|entry|hentry|h-entry|main|page|pagination|post|'
    r'text|blog|story',
    caseSensitive: false,
  );
  static final _negative = RegExp(
    r'-ad-|hidden|^hid$| hid$| hid |^hid |banner|combx|comment|com-|contact|'
    r'footer|gdpr|masthead|media|meta|outbrain|promo|related|scroll|share|'
    r'shoutbox|sidebar|skyscraper|sponsor|shopping|tags|widget',
    caseSensitive: false,
  );

  final _scores = <Element, double>{};

  String run(Element body) {
    _prune(body);
    final top = _bestCandidate(body);
    if (top == null) return '';
    final parts = <Element>[];
    final parent = top.parent;
    final topScore = _scores[top] ?? 0;
    final threshold = math.max(10.0, topScore * 0.2);
    if (parent == null) {
      parts.add(top);
    } else {
      for (final sibling in parent.children) {
        if (identical(sibling, top)) {
          parts.add(sibling);
          continue;
        }
        final score = _scores[sibling];
        if (score != null && score * (1 - _linkDensity(sibling)) >= threshold) {
          parts.add(sibling);
        } else if (sibling.localName == 'p') {
          final text = _text(sibling);
          final density = _linkDensity(sibling);
          if ((text.length > 80 && density < 0.25) ||
              (text.isNotEmpty &&
                  density == 0 &&
                  RegExp(r'\.( |$)').hasMatch(text))) {
            parts.add(sibling);
          }
        }
      }
    }
    final out = _Markdown(base, title);
    for (final part in parts) {
      out.block(part, 0);
    }
    return out.result();
  }

  /// Removes what is never the article.
  void _prune(Element root) {
    for (final e in root.querySelectorAll('*').toList()) {
      if (e.parent == null) continue;
      final name = e.localName ?? '';
      if (_dropped.contains(name)) {
        e.remove();
        continue;
      }
      if (e.attributes.containsKey('hidden') ||
          e.attributes['aria-hidden'] == 'true' ||
          RegExp(
            r'display\s*:\s*none|visibility\s*:\s*hidden',
          ).hasMatch(e.attributes['style'] ?? '')) {
        e.remove();
        continue;
      }
      final role = e.attributes['role'] ?? '';
      if (const {
        'navigation',
        'banner',
        'contentinfo',
        'complementary',
        'menu',
        'menubar',
        'dialog',
        'alert',
        'search',
      }.contains(role)) {
        e.remove();
        continue;
      }
      if (name == 'body' ||
          name == 'a' ||
          name == 'article' ||
          name == 'main') {
        continue;
      }
      final match = '${e.className} ${e.id}';
      if (_unlikely.hasMatch(match) &&
          !_maybe.hasMatch(match) &&
          !_hasAncestor(e, const {'table', 'code', 'pre'})) {
        e.remove();
      }
    }
    // A header holds the site's logo and menus, unless it is the article's.
    for (final e in root.querySelectorAll('header').toList()) {
      if (!_hasAncestor(e, const {'article', 'main'})) e.remove();
    }
  }

  static bool _hasAncestor(Element e, Set<String> names) {
    for (var p = e.parent; p != null; p = p.parent) {
      if (names.contains(p.localName)) return true;
    }
    return false;
  }

  Element? _bestCandidate(Element body) {
    final paragraphs = body.querySelectorAll('p, pre, td, li, blockquote');
    for (final p in paragraphs) {
      final text = _text(p);
      if (text.length < 25) continue;
      final parent = p.parent;
      if (parent == null) continue;
      final score =
          1 +
          text.split(RegExp(r'[,，、]')).length.toDouble() +
          math.min(text.length / 100, 3);
      _addScore(parent, score);
      final grand = parent.parent;
      if (grand != null) _addScore(grand, score / 2);
      final great = grand?.parent;
      if (great != null) _addScore(great, score / 6);
    }
    Element? best;
    var bestScore = 0.0;
    _scores.forEach((e, s) {
      final scaled = s * (1 - _linkDensity(e));
      _scores[e] = scaled;
      if (scaled > bestScore) {
        best = e;
        bestScore = scaled;
      }
    });
    // A lone <article> or <main> with text is the page's own choice.
    if (best == null) {
      final marked =
          body.querySelector('article') ?? body.querySelector('main');
      if (marked != null && _text(marked).length > 140) return marked;
    }
    return best;
  }

  void _addScore(Element e, double score) {
    if (!_scores.containsKey(e)) {
      _scores[e] = _initial(e);
    }
    _scores[e] = _scores[e]! + score;
  }

  double _initial(Element e) {
    var score = switch (e.localName) {
      'article' => 10.0,
      'main' || 'section' => 6.0,
      'div' => 5.0,
      'pre' || 'td' || 'blockquote' => 3.0,
      'address' ||
      'ol' ||
      'ul' ||
      'dl' ||
      'dd' ||
      'dt' ||
      'li' ||
      'form' => -3.0,
      'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6' || 'th' => -5.0,
      _ => 0.0,
    };
    final match = '${e.className} ${e.id}';
    if (_negative.hasMatch(match)) score -= 25;
    if (_positive.hasMatch(match)) score += 25;
    return score;
  }

  static double _linkDensity(Element e) {
    final length = _text(e).length;
    if (length == 0) return 0;
    var links = 0;
    for (final a in e.querySelectorAll('a')) {
      final href = a.attributes['href'] ?? '';
      links += (_text(a).length * (href.startsWith('#') ? 0.3 : 1)).round();
    }
    return links / length;
  }

  static String _text(Element e) =>
      e.text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Writes elements as Markdown, one block per line.
class _Markdown {
  _Markdown(this.base, this.title);

  final Uri base;
  final String title;
  final _lines = <String>[];

  static const _blocks = {
    'p',
    'div',
    'section',
    'article',
    'main',
    'header',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'ul',
    'ol',
    'li',
    'blockquote',
    'pre',
    'table',
    'figure',
    'figcaption',
    'dl',
    'dt',
    'dd',
    'hr',
    'br',
    'details',
    'summary',
    'center',
    'address',
  };

  static final _isFence = RegExp(r'^(```+|~~~+)$');

  String result() {
    // Not two of the same line in a row (a teaser repeating the heading).
    final out = <String>[];
    for (final line in _lines) {
      if (out.isNotEmpty && out.last == line) continue;
      out.add(line);
    }
    return out.join('\n');
  }

  /// Adds a line of text: every one goes through here, those of a code block
  /// do not.
  void _add(String line) {
    if (line.trim().isEmpty) return;
    _lines.add(PageSyntax.plain(line));
  }

  /// Writes [e] as blocks; [depth] is the nesting of lists.
  void block(Element e, int depth) {
    final name = e.localName ?? '';
    switch (name) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final text = _inline(e).trim();
        if (text.isEmpty) return;
        // The note's title is the page's: a first heading repeating it goes.
        if (name == 'h1' &&
            ReadablePage._clean(text).toLowerCase() == title.toLowerCase()) {
          return;
        }
        final level = switch (name) {
          'h1' || 'h2' => 2,
          _ => 3,
        };
        _add('${'#' * level} ${_escapeStart(text)}');
      case 'ul' || 'ol':
        var n = 1;
        for (final li in e.children) {
          if (li.localName != 'li') {
            block(li, depth);
            continue;
          }
          _listItem(li, depth, name == 'ol' ? '${n++}.' : '-');
        }
      case 'li':
        _listItem(e, depth, '-');
      case 'blockquote':
        final before = _lines.length;
        _flow(e, depth);
        String? fence;
        for (var i = before; i < _lines.length; i++) {
          // Code in a quote stays a code block: quoted line by line it would
          // be text, read for links and tags.
          if (fence != null) {
            if (_lines[i] == fence) fence = null;
            continue;
          }
          if (_isFence.hasMatch(_lines[i])) {
            fence = _lines[i];
            continue;
          }
          final line = _lines[i].trimLeft();
          _lines[i] = '> ${line.startsWith('> ') ? line.substring(2) : line}';
        }
      case 'pre':
        final code = e.text.replaceAll(RegExp(r'\s+$'), '');
        if (code.trim().isEmpty) return;
        // Longer than any in the code, which would end the block early.
        var fence = code.contains('```') ? '~~~' : '```';
        while (code.contains(fence)) {
          fence += fence[0];
        }
        _lines.add(fence);
        _lines.addAll(code.split('\n'));
        _lines.add(fence);
      case 'table':
        _table(e, depth);
      case 'hr' || 'br' || 'img' || 'picture' || 'video' || 'audio':
        return;
      case 'figure':
        final caption = e.querySelector('figcaption');
        if (caption != null) {
          final text = _inline(caption).trim();
          if (text.isNotEmpty) _add('*${text.replaceAll('*', '')}*');
        } else {
          _flow(e, depth);
        }
      default:
        _flow(e, depth);
    }
  }

  /// The children of [e]: runs of inline content become paragraphs, block
  /// children are written in their place.
  void _flow(Element e, int depth) {
    final run = StringBuffer();
    void flush() {
      final text = run.toString().trim();
      run.clear();
      if (text.isNotEmpty) _add(_escapeStart(text));
    }

    for (final node in e.nodes) {
      if (node is Element && _isBlock(node)) {
        flush();
        if (node.localName == 'br') continue;
        block(node, depth);
      } else {
        run.write(_inlineNode(node));
      }
    }
    flush();
  }

  bool _isBlock(Element e) {
    if (_blocks.contains(e.localName)) return true;
    // An inline element that holds blocks (a link around a card) is one too.
    return e.children.any(_isBlock);
  }

  void _listItem(Element li, int depth, String marker) {
    final indent = '  ' * depth;
    final inline = StringBuffer();
    final nested = <Element>[];
    for (final node in li.nodes) {
      if (node is Element &&
          (node.localName == 'ul' || node.localName == 'ol')) {
        nested.add(node);
      } else if (node is Element && _isBlock(node)) {
        // A paragraph inside an item is its text.
        inline.write(' ${_inline(node)} ');
      } else {
        inline.write(_inlineNode(node));
      }
    }
    final text = ReadablePage._clean(inline.toString());
    if (text.isNotEmpty) _add('$indent$marker $text');
    for (final list in nested) {
      block(list, text.isEmpty ? depth : depth + 1);
    }
  }

  void _table(Element table, int depth) {
    // A table that holds tables, or a single column, is layout.
    final rows = [
      for (final row in table.querySelectorAll('tr'))
        if (_closestTable(row) == table) row,
    ];
    final cells = [
      for (final row in rows)
        [
          for (final c in row.children)
            if (c.localName == 'td' || c.localName == 'th')
              ReadablePage._clean(_inline(c)).replaceAll('|', r'\|'),
        ],
    ];
    final width = cells.fold<int>(0, (m, r) => math.max(m, r.length));
    if (table.querySelector('table') != null || width < 2 || cells.length < 2) {
      _flow(table, depth);
      return;
    }
    String line(List<String> r) =>
        '| ${[...r, ...List.filled(width - r.length, '')].join(' | ')} |';
    _add(line(cells.first));
    _lines.add('|${List.filled(width, ' --- ').join('|')}|');
    for (final r in cells.skip(1)) {
      _add(line(r));
    }
  }

  static Element? _closestTable(Element e) {
    for (var p = e.parent; p != null; p = p.parent) {
      if (p.localName == 'table') return p;
    }
    return null;
  }

  String _inline(Element e) => e.nodes.map(_inlineNode).join();

  String _inlineNode(Node node) {
    if (node is Text) return node.text.replaceAll(RegExp(r'\s+'), ' ');
    if (node is! Element) return '';
    final name = node.localName;
    final inner = _inline(node);
    String wrap(String marker) {
      final t = inner.trim();
      if (t.isEmpty || t.contains(marker)) return inner;
      // Markers hug the words: spaces go outside.
      final lead = inner.startsWith(' ') ? ' ' : '';
      final trail = inner.endsWith(' ') ? ' ' : '';
      return '$lead$marker$t$marker$trail';
    }

    switch (name) {
      case 'br':
        return ' ';
      case 'img' || 'picture' || 'svg' || 'video' || 'audio' || 'sup':
        return '';
      case 'strong' || 'b':
        return wrap('**');
      case 'em' || 'i':
        return wrap('*');
      case 'code' || 'kbd' || 'samp':
        return wrap('`');
      case 's' || 'del' || 'strike':
        return wrap('~~');
      case 'mark':
        return wrap('==');
      case 'a':
        final text = inner.trim().replaceAll(RegExp(r'[\[\]]'), '');
        final href = node.attributes['href']?.trim() ?? '';
        if (text.isEmpty) return '';
        final target = Uri.tryParse(href);
        if (href.isEmpty || href.startsWith('#') || target == null) {
          return inner;
        }
        final resolved = base.resolveUri(target);
        if (resolved.scheme != 'http' && resolved.scheme != 'https') {
          return inner;
        }
        final link = BlockParser.encodeLinkAddress(resolved.toString());
        final lead = inner.startsWith(' ') ? ' ' : '';
        final trail = inner.endsWith(' ') ? ' ' : '';
        return '$lead[$text]($link)$trail';
      default:
        return inner;
    }
  }

  /// A fence or a rule at the start of a paragraph would swallow the lines
  /// after it: it is broken by a space.
  static String _escapeStart(String text) =>
      RegExp(r'^(```|~~~|---|\*\*\*|___)').hasMatch(text)
          ? '${text.substring(0, 1)} ${text.substring(1)}'
          : text;
}
