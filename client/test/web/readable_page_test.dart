import 'dart:convert';

import 'package:Cephal/web/readable_page.dart';
import 'package:Cephal/web/page_text.dart';
import 'package:Cephal/web/web_capture.dart';
import 'package:flutter_test/flutter_test.dart';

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
    expect(
      PageText.markdownOf(page).split('\n').last,
      'Un site.',
    );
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
}
