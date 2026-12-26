import 'dart:convert';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:Cephal/utils/markdown_parser.dart';
import 'package:Cephal/web/page_fetcher.dart';
import 'package:Cephal/web/page_syntax.dart';
import 'package:Cephal/web/readable_page.dart';
import 'package:Cephal/web/page_text.dart';
import 'package:Cephal/web/web_capture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/support.dart';

const _page = '''
<!doctype html>
<html><head>
<meta charset="utf-8">
<title>Les tardigrades survivent au vide | Le Journal</title>
<meta property="og:site_name" content="Le Journal">
<meta property="og:description" content="Une étude sur les tardigrades.">
<meta name="author" content="Marie Curie">
<meta property="article:published_time" content="2026-12-01T08:00:00Z">
</head><body>
<header class="site-header"><a href="/">Le Journal</a><nav><a href="/a">Monde</a><a href="/b">Sciences</a></nav></header>
<div class="cookie-banner">Nous utilisons des cookies, accepte-les.</div>
<main>
<article class="post-content">
<h1>Les tardigrades survivent au vide</h1>
<p>Les tardigrades, ces animaux de moins d'un millimètre, résistent au vide spatial, au froid extrême et aux radiations, selon une <a href="/etude">étude publiée</a> cette semaine.</p>
<h2>Une résistance hors du commun</h2>
<p>Placés en orbite pendant dix jours, la plupart des individus ont <strong>repris vie</strong> après réhydratation, ce qui surprend encore les biologistes du monde entier.</p>
<ul><li>Vide spatial</li><li>Radiations<ul><li>UV</li></ul></li></ul>
<blockquote><p>C'est un résultat remarquable, et inattendu.</p></blockquote>
<pre><code>vivants = 0.68</code></pre>
<table><tr><th>Milieu</th><th>Survie</th></tr><tr><td>Vide</td><td>68 %</td></tr></table>
<figure><img src="t.jpg"><figcaption>Un tardigrade au microscope.</figcaption></figure>
<p>Voir aussi [[Une autre note]] sur le sujet, avec des détails, des chiffres et des sources.</p>
</article>
</main>
<aside class="sidebar"><p>Les plus lus : un article, un autre article, encore un article.</p></aside>
<div class="comments"><p>Super article, merci beaucoup, vraiment, je partage partout.</p></div>
<footer><p>© Le Journal, tous droits réservés, mentions légales, contact.</p></footer>
<script>var x = "ne pas garder, jamais, dans la note";</script>
</body></html>
''';

void main() {
  final url = Uri.parse('https://journal.example/sciences/tardigrades');

  test('keeps the article and leaves menus, banners and comments out', () {
    final page = ReadablePage.parse(_page, url);
    expect(page.title, 'Les tardigrades survivent au vide');
    expect(page.siteName, 'Le Journal');
    expect(page.author, 'Marie Curie');
    expect(page.description, 'Une étude sur les tardigrades.');
    expect(page.hasArticle, isTrue);

    final lines = page.markdown.split('\n');
    expect(lines, [
      'Les tardigrades, ces animaux de moins d\'un millimètre, résistent au '
          'vide spatial, au froid extrême et aux radiations, selon une '
          '[étude publiée](https://journal.example/etude) cette semaine.',
      '## Une résistance hors du commun',
      'Placés en orbite pendant dix jours, la plupart des individus ont '
          '**repris vie** après réhydratation, ce qui surprend encore les '
          'biologistes du monde entier.',
      '- Vide spatial',
      '- Radiations',
      '  - UV',
      '> C\'est un résultat remarquable, et inattendu.',
      '```',
      'vivants = 0.68',
      '```',
      '| Milieu | Survie |',
      '| --- | --- |',
      '| Vide | 68 % |',
      '*Un tardigrade au microscope.*',
      'Voir aussi [ [Une autre note] ] sur le sujet, avec des détails, des '
          'chiffres et des sources.',
    ]);
    for (final word in [
      'cookies',
      'Monde',
      'plus lus',
      'Super',
      '©',
      'var x',
    ]) {
      expect(page.markdown, isNot(contains(word)), reason: word);
    }
  });

  test('the note starts with the title and the link; the page\'s text, '
      'under the link, with the byline', () {
    final page = ReadablePage.parse(_page, url);
    final md = WebCapture.markdownOf(page, source: url.toString());
    expect(md.split('\n'), [
      '# Les tardigrades survivent au vide',
      '<https://journal.example/sciences/tardigrades>',
    ]);
    expect(
      PageText.markdownOf(page).split('\n').first,
      '*Le Journal · Marie Curie · 2026-12-01*',
    );
  });

  test('a page without an article keeps its description', () {
    final page = ReadablePage.parse(
      '<html><head><title>Accueil</title>'
      '<meta name="description" content="Un site.">'
      '</head><body><nav><a href="/">Menu</a></nav></body></html>',
      url,
    );
    expect(page.hasArticle, isFalse);
    expect(page.title, 'Accueil');
    expect(PageText.markdownOf(page).split('\n').last, 'Un site.');
  });

  test('a page without a title takes its host', () {
    final page = ReadablePage.parse('<html><body></body></html>', url);
    expect(page.title, 'journal.example');
  });

  test('decodes Latin-1 pages by their header or their meta', () {
    final bytes = latin1.encode('<p>Été à Noël</p>');
    expect(
      ReadablePage.decode(bytes, contentType: 'text/html; charset=ISO-8859-1'),
      '<p>Été à Noël</p>',
    );
    final withMeta = latin1.encode('<meta charset="windows-1252"><p>Été</p>');
    expect(ReadablePage.decode(withMeta), contains('Été'));
    expect(ReadablePage.decode(utf8.encode('<p>Été</p>')), '<p>Été</p>');
  });

  test('an address with parentheses is still a link', () {
    const text =
        'Un paragraphe assez long, avec des virgules, des mots et des liens.';
    for (final (address, written) in [
      ('/wiki/Mercury_(planet)', '/wiki/Mercury_%28planet%29'),
      ('/wiki/Mercury_%28planet%29', '/wiki/Mercury_%28planet%29'),
      ('/a(b(c)d)', '/a%28b%28c%29d%29'),
      ('/q?x=(1', '/q?x=%281'),
      ('/wiki/Plain#S_(t)', '/wiki/Plain#S_%28t%29'),
    ]) {
      final page = ReadablePage.parse(
        '<html><body><article><p>$text</p><p>$text '
        '(<a href="$address">Mercure</a>)</p></article></body></html>',
        Uri.parse('https://fr.example/'),
      );
      final line = page.markdown.split('\n').last;
      expect(line, endsWith('([Mercure](https://fr.example$written))'));
      expect(InlineStyles.parse(line).single.url, 'https://fr.example$written');
    }
  });

  group('the text of a page makes no link, reference or tag', () {
    // What the page writes, and what the note keeps.
    const syntaxes = {
      'a link': ('voir [[Home]] ici', 'voir [ [Home] ] ici'),
      'a reference': ('voir ((abc-1)) ici', 'voir ( (abc-1) ) ici'),
      'a number': ('issue #12 ici', 'issue #\u206012 ici'),
      'a tag': ('avec #flutter/web ici', 'avec #\u2060flutter/web ici'),
    };
    const places = {
      'a paragraph': '<p>X</p>',
      'text in no paragraph': '<div>X</div>',
      'a heading': '<h2>X</h2>',
      'a list item': '<ul><li>X</li></ul>',
      'a numbered item': '<ol><li>X</li></ol>',
      'a nested item': '<ul><li>a<ul><li>X</li></ul></li></ul>',
      'a paragraph of an item': '<ul><li><p>X</p></li></ul>',
      'a quote': '<blockquote><p>X</p></blockquote>',
      'a header cell':
          '<table><tr><th>X</th><th>b</th></tr>'
          '<tr><td>c</td><td>d</td></tr></table>',
      'a cell':
          '<table><tr><th>a</th><th>b</th></tr>'
          '<tr><td>c</td><td>X</td></tr></table>',
      'a table made for layout': '<table><tr><td>X</td></tr></table>',
      'a caption':
          '<figure><img src="a.png"><figcaption>X</figcaption>'
          '</figure>',
      'bold text': '<p><b>X</b></p>',
      'the text of a link': '<p><a href="/x">X</a></p>',
    };

    String article(String body) =>
        ReadablePage.parse(
          '<html><head><title>Titre</title></head><body><article>'
          '<p>Un premier paragraphe, assez long, pour que l\'article soit '
          'trouvé, avec des virgules, et des mots.</p>$body</article></body></html>',
          url,
        ).markdown;

    void expectNothing(String markdown) {
      for (final block in MarkdownParser.parse(markdown).blocks) {
        if (block.type.isVerbatim) continue;
        expect(BlockParser.parseLinks(block.text), isEmpty, reason: '$block');
        expect(
          BlockParser.parseBlockRefs(block.text),
          isEmpty,
          reason: '$block',
        );
        expect(BlockParser.parseTags(block.text), isEmpty, reason: '$block');
      }
    }

    for (final MapEntry(key: place, value: html) in places.entries) {
      for (final MapEntry(key: syntax, value: (written, kept))
          in syntaxes.entries) {
        test('$syntax in $place', () {
          final markdown = article(html.replaceAll('X', written));
          // The text of a named link has no brackets at all.
          final expected =
              place == 'the text of a link' && syntax == 'a link'
                  ? 'voir Home ici'
                  : kept;
          expect(markdown, contains(expected));
          expectNothing(markdown);
        });
      }
    }

    test('nor when it is written across elements', () {
      for (final body in [
        '<p>[<span>[Home]</span>]</p>',
        '<p>(<span>(abc-1)</span>)</p>',
        '<p>#<b></b><span>flutter</span></p>',
        '<figure><figcaption>(*(abc)*) #*tag</figcaption></figure>',
        '<p>[[[Home]]] (((abc))) ##tag</p>',
      ]) {
        expectNothing(article(body));
      }
    });

    test('a code block is left as it is, in a quote too', () {
      const code = '#include [[Home]] ((abc-1))\n#define x';
      for (final body in [
        '<pre>$code</pre>',
        '<blockquote><p>Avant.</p><pre>$code</pre><p>#après</p></blockquote>',
      ]) {
        final markdown = article(body);
        final blocks = MarkdownParser.parse(markdown).blocks;
        expect(
          [
            for (final b in blocks)
              if (b.type == BlockType.code) b.text,
          ],
          [code],
        );
        expectNothing(markdown);
      }
    });

    test('the fences written in a code block do not end it', () {
      const code = '```\n#a\n```\n~~~\n#b\n~~~\n#c';
      final markdown = article('<pre>$code</pre>');
      expect(MarkdownParser.parse(markdown).blocks.last.text, code);
      expectNothing(markdown);
    });

    test('code inside a sentence gets a space, which shows, not an invisible '
        'character that would be copied with it', () {
      final markdown = article('<p>Écrire <code>#include</code> avant.</p>');
      expect(markdown, contains('Écrire `# include` avant.'));
      expect(markdown, isNot(contains(BlockParser.tagBreak)));
      expectNothing(markdown);
    });

    test('the address of a link stays the same address', () {
      for (final address in [
        'https://x.example/page#section',
        'https://x.example/#section',
        'https://x.example/issues/#12',
        'https://x.example/a?q=#section',
        'https://x.example/a-#été',
        'https://x.example/a?b[c[d]]=1',
      ]) {
        final markdown = article('<p>Voir (<a href="$address">ça</a>).</p>');
        final line = markdown.split('\n').last;
        final link = InlineStyles.parse(line).single;
        expect(Uri.parse(link.url!), Uri.parse(address));
        expect(line, isNot(contains(BlockParser.tagBreak)));
        // The parenthesis after the address is not pushed away from it.
        expect(
          line,
          endsWith(
            '.example${link.url!.split('.example').last}))'
            '.',
          ),
        );
        expectNothing(markdown);
      }
      // Written in the text too.
      expect(
        PageSyntax.plain('Voir https://x.example/#a et https://x.example/b#c'),
        'Voir https://x.example/#a et https://x.example/b#c',
      );
    });

    test('text that is none of them is left alone', () {
      for (final text in [
        'Du C# et du F#, a#b, # seul',
        'une parenthèse (dans une autre (celle-ci))',
        'un tableau a[0] et f(x)',
      ]) {
        expect(PageSyntax.plain(text), text);
      }
    });

    test('nor the byline, the description and the title', () {
      final page = ReadablePage.parse(
        '<html><head><title>[[Home]] ((abc-1)) Issue #12 en C#</title>'
        '<meta property="og:site_name" content="#site [[Home]]">'
        '<meta name="author" content="((abc-1)) #auteur">'
        '<meta name="description" content="Un #site, [[Home]], ((abc-1)).">'
        '</head><body></body></html>',
        url,
      );
      expect(page.hasArticle, isFalse);
      expect(PageText.markdownOf(page).split('\n'), [
        '*#\u2060site [ [Home] ] · ( (abc-1) ) #\u2060auteur*',
        'Un #\u2060site, [ [Home] ], ( (abc-1) ).',
      ]);
      expectNothing(PageText.markdownOf(page));
      // Nothing invisible in a title: it is typed in links.
      expect(page.title, 'Home (abc-1) Issue 12 en C#');
      expectNothing('# ${page.title}');
      for (final title in ['#[12]', '([(abc)])', '(((abc)))', '##a', '#-#a']) {
        expectNothing('# ${PageSyntax.title(title)}');
      }
    });

    test('a first heading that repeats the title still goes', () {
      final page = ReadablePage.parse(
        '<html><head><title>Issue #12</title></head><body><article>'
        '<h1>Issue #12</h1><p>Un paragraphe assez long, avec des virgules, '
        'et des mots.</p></article></body></html>',
        url,
      );
      expect(page.title, 'Issue 12');
      expect(page.markdown, startsWith('Un paragraphe'));
    });

    test('a page captured leaves no link, reference or tag, and its words '
        'are found', () async {
      final db = await openTestDatabase();
      BlockDatabase.useDatabaseForTesting(db);
      addTearDown(() async {
        BlockDatabase.useDatabaseForTesting(null);
        await db.close();
      });
      // The note and the block the page would point to.
      final home = await addBlock(BlockType.note, 'Home', null);
      final written = syntaxes.values.map((s) => s.$1).join(', ');
      final source =
          '<html><head><title>Issue #12 [[Home]]</title>'
          '<meta name="author" content="#auteur [[Home]]"></head><body>'
          '<article><p>Un paragraphe assez long, avec des virgules, et des '
          'mots, ((${home})) #flutter.</p>'
          '${places.values.join().replaceAll('X', written)}'
          '<pre>#include [[Home]]</pre></article></body></html>';
      final page = await WebCapture(
        fetcher: PageFetcher(
          client: MockClient(
            (_) async => http.Response(
              source,
              200,
              headers: {'content-type': 'text/html; charset=utf-8'},
            ),
          ),
        ),
        indexMedia: false,
      ).capture(url.toString());

      expect(page.hasArticle, isTrue);
      expect(page.title, 'Issue 12 Home');
      for (final table in ['links', 'block_references', 'block_tags']) {
        expect(await db.query(table), isEmpty, reason: table);
      }
      // The editor reads them from the text again when it saves.
      final texts = await db.rawQuery(
        'SELECT bc.content AS content FROM block_content bc '
        'JOIN block b ON b.id = bc.block_id '
        "WHERE b.type NOT IN ('code', 'tableColumn', 'tableRow')",
      );
      expect(texts.length, greaterThan(places.length));
      for (final row in texts) {
        final text = row['content'] as String? ?? '';
        expect(BlockParser.extractLinkTitles(text), isEmpty, reason: text);
        expect(BlockParser.extractBlockRefIds(text), isEmpty, reason: text);
        expect(BlockParser.extractTags(text), isEmpty, reason: text);
      }
      for (final word in ['flutter', '#flutter', 'include']) {
        expect(
          await BlockContentDatabase.instance.searchBlocks(word),
          isNotEmpty,
          reason: word,
        );
      }
      // The invisible character is not in the index: FTS4, on some phones,
      // would take it for a letter.
      final indexed = await db.query('block_content_fts');
      expect(
        indexed.where((r) => '${r['content']}'.contains(BlockParser.tagBreak)),
        isEmpty,
      );
    });
  });
}
