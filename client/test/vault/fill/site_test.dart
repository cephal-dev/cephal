import 'dart:io';

import 'package:Cephal/vault/fill/site.dart';
import 'package:flutter_test/flutter_test.dart';

/// Which login for which site (vault design §8.1): the table every platform
/// will be checked against.
void main() {
  final suffixes = PublicSuffixes.parse(
    File(PublicSuffixes.asset).readAsStringSync(),
  );

  test('the site a host belongs to', () {
    // Cases of the list's own tests (publicsuffix.org/list/test_psl.txt).
    const cases = {
      'com': null,
      'example.com': 'example.com',
      'a.b.example.com': 'example.com',
      'example.co.uk': 'example.co.uk',
      'login.example.co.uk': 'example.co.uk',
      'co.uk': null,
      'c.kobe.jp': null,
      'b.c.kobe.jp': 'b.c.kobe.jp',
      'a.b.c.kobe.jp': 'b.c.kobe.jp',
      'city.kobe.jp': 'city.kobe.jp',
      'www.city.kobe.jp': 'city.kobe.jp',
      'ck': null,
      'test.ck': null,
      'b.test.ck': 'b.test.ck',
      'www.ck': 'www.ck',
      'www.www.ck': 'www.ck',
      'github.io': null,
      'someone.github.io': 'someone.github.io',
      // A suffix the list does not know: the last name.
      'a.example.nosuchtld': 'example.nosuchtld',
      'localhost': null,
      '192.168.1.1': null,
      '::1': null,
      'a..com': null,
    };
    cases.forEach((host, site) {
      expect(suffixes.siteOf(host), site, reason: host);
    });
  });

  test('a host is always written the same way', () {
    // From RFC 3492 §7.1 and the registries' own examples.
    const cases = {
      'Example.COM.': 'example.com',
      'bücher.example': 'xn--bcher-kva.example',
      'münchen.de': 'xn--mnchen-3ya.de',
      '食狮.公司.cn': 'xn--85x722f.xn--55qx5d.cn',
      'пример.испытание': 'xn--e1afmkfd.xn--80akhbyknj4f',
      '他们为什么不说中文': 'xn--ihqwcrb4cv8a8dqg056pqjye',
      '例え。テスト': 'xn--r8jz45g.xn--zckzah',
      'Pročprostěnemluvíčesky': 'xn--proprostnemluvesky-uyb24dma41a',
    };
    cases.forEach((host, ascii) {
      expect(asciiHost(host), ascii, reason: host);
    });
    // Two letters that look alike are two sites.
    expect(asciiHost('аpple.com'), isNot(asciiHost('apple.com')));
  });

  test('what a user types as a site', () {
    const cases = {
      'example.com': 'https://example.com',
      ' https://www.Example.com/login?x=1 ': 'https://www.example.com',
      'http://192.168.1.1:8080/': 'http://192.168.1.1',
      // Who is before the @ is not the site.
      'https://bank.com@evil.net/': 'https://evil.net',
      'bücher.example/a': 'https://xn--bcher-kva.example',
      '': null,
      'my bank': null,
      'ftp://example.com': null,
      'javascript://alert(1)': null,
    };
    cases.forEach((text, address) {
      expect(SiteAddress.parse(text)?.toString(), address, reason: text);
    });
  });

  test('a login is offered on its own site only', () {
    SiteMatch? on(String saved, String shown) => matchSite(
      SiteAddress.parse(saved)!,
      SiteAddress.parse(shown)!,
      suffixes,
    );
    const host = SiteMatch.host, site = SiteMatch.site;
    for (final (saved, shown, match) in <(String, String, SiteMatch?)>[
      ('example.com', 'https://example.com/login', host),
      ('https://accounts.example.com', 'https://example.com', site),
      ('example.com', 'https://accounts.example.com', site),
      ('example.co.uk', 'https://www.example.co.uk', site),
      // Names made to look like it.
      ('example.com', 'https://example.com.evil.net', null),
      ('example.com', 'https://notexample.com', null),
      ('example.com', 'https://example.org', null),
      ('example.com', 'https://evil.net/example.com', null),
      ('apple.com', 'https://аpple.com', null),
      // Two customers of the same host are two sites.
      ('one.github.io', 'https://two.github.io', null),
      ('github.io', 'https://two.github.io', null),
      ('one.co.uk', 'https://two.co.uk', null),
      // A page anyone on the network can change.
      ('https://example.com', 'http://example.com', null),
      ('example.com', 'http://example.com', null),
      ('http://example.com', 'http://example.com', host),
      ('http://example.com', 'https://example.com', host),
      // At home, without https.
      ('192.168.1.1', 'http://192.168.1.1', host),
      ('https://192.168.1.1', 'http://192.168.1.1', null),
      ('192.168.1.1', 'http://192.168.1.2', null),
      ('localhost', 'http://localhost:3000', host),
    ]) {
      expect(on(saved, shown), match, reason: '$saved on $shown');
    }
    // A browser that does not say how the page came.
    expect(
      matchSite(
        SiteAddress.parse('https://example.com')!,
        const SiteAddress('example.com'),
        suffixes,
      ),
      host,
    );
  });
}
