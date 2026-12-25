import 'dart:io';

import 'package:Cephal/vault/fill/fill.dart';
import 'package:Cephal/vault/fill/fill_host.dart';
import 'package:Cephal/vault/fill/site.dart';
import 'package:Cephal/vault/vault_item.dart';
import 'package:flutter_test/flutter_test.dart';

/// What is offered to a page or an app, and what is saved from it.
void main() {
  final suffixes = PublicSuffixes.parse(
    File(PublicSuffixes.asset).readAsStringSync(),
  );
  var at = 0;

  VaultItem item(String id, VaultData data, {bool deleted = false}) =>
      VaultItem.of(id, [
        VaultRevision(
          id: 'r-$id',
          after: const [],
          at: ++at,
          device: 'Phone',
          data: data,
          deleted: deleted,
        ),
      ]);

  VaultItem login(
    String id, {
    String user = 'me',
    String password = 'secret',
    List<String> urls = const [],
    List<VaultApp> apps = const [],
    bool deleted = false,
  }) => item(
    id,
    VaultData.login(
      name: id,
      username: user,
      password: password,
      urls: urls,
    ).copyWith({
      if (apps.isNotEmpty) 'apps': [for (final a in apps) a.toJson()],
    }),
    deleted: deleted,
  );

  FillTarget page(
    String host, {
    String scheme = 'https',
    String? page,
    bool browser = true,
  }) =>
      FillTarget.parse({
        'package': 'com.android.chrome',
        'label': 'Chrome',
        'cert': 'aa',
        'browser': browser,
        'host': host,
        'scheme': scheme,
        'page': page ?? host,
      })!;

  FillTarget app(String package, {String cert = 'cc'}) =>
      FillTarget.parse({
        'package': package,
        'label': 'Bank',
        'cert': cert,
        'browser': false,
        'host': '',
      })!;

  List<String> found(FillTarget target, List<VaultItem> items) => [
    for (final i in target.matches(items, suffixes)) i.id,
  ];

  test('the logins of a page, the closest first, then the last changed', () {
    final items = [
      login('site', urls: ['example.com']),
      login('old', urls: ['https://login.example.com']),
      login('new', urls: ['other.org', 'https://login.example.com/a']),
      login('fake', urls: ['example.com.evil.net']),
      login('deleted', urls: ['example.com'], deleted: true),
      login('none'),
      item('note', VaultData.note(name: 'example.com', note: 'x')),
    ];
    expect(found(page('login.example.com'), items), ['new', 'old', 'site']);
    expect(found(page('evil.net'), items), ['fake']);
    expect(found(page('example.com', scheme: 'http'), items), isEmpty);
  });

  test('an app gets the logins linked to it, by its signature too', () {
    const bank = VaultApp(package: 'com.bank', cert: 'cc', name: 'Bank');
    final items = [
      login('bank', apps: [bank]),
      login('site', urls: ['bank.com']),
    ];
    expect(found(app('com.bank'), items), ['bank']);
    // Another app that took its name.
    expect(found(app('com.bank', cert: 'dd'), items), isEmpty);
    expect(found(app('com.bank', cert: ''), items), isEmpty);
    expect(app('com.bank', cert: '').isSure(suffixes), isFalse);
  });

  test('a page is believed from a known browser, and in its own frame', () {
    expect(page('example.com').isSure(suffixes), isTrue);
    expect(page('example.com', browser: false).isSure(suffixes), isFalse);
    expect(
      page('login.example.com', page: 'www.example.com').isSure(suffixes),
      isTrue,
    );
    expect(page('example.com', page: 'evil.net').isSure(suffixes), isFalse);
    // Two customers of one host.
    expect(page('a.github.io', page: 'b.github.io').isSure(suffixes), isFalse);
  });

  group('what was typed', () {
    SavePlan plan(
      FillTarget target,
      List<VaultItem> items, {
      String user = 'me',
      String password = 'secret',
    }) => SavePlan.of(
      target: target,
      username: user,
      password: password,
      items: items,
      suffixes: suffixes,
    );

    test('is new, or known, or changes a login', () {
      final items = [
        login('mine', urls: ['example.com']),
        login('hers', user: 'her@example.com', urls: ['example.com']),
      ];
      final target = page('example.com');
      expect(plan(target, const []).suggested, isNull);
      expect(plan(target, items).isKnown, isTrue);
      expect(plan(target, items, password: 'other').isKnown, isFalse);
      expect(plan(target, items, password: 'other').suggested?.id, 'mine');
      expect(
        plan(
          target,
          items,
          user: ' Her@Example.com',
          password: 'x',
        ).suggested?.id,
        'hers',
      );
      final another = plan(target, items, user: 'him', password: 'x');
      expect(another.suggested, isNull);
      expect(another.choices.map((i) => i.id), ['hers', 'mine']);
      // The same words elsewhere are another login.
      expect(plan(page('example.org'), items).isKnown, isFalse);
    });

    test('without a name, is of the only login there is', () {
      final one = [
        login('mine', urls: ['example.com']),
      ];
      final target = page('example.com');
      expect(plan(target, one, user: '', password: 'x').suggested?.id, 'mine');
      expect(plan(target, one, user: '').isKnown, isTrue);
      final two = [
        ...one,
        login('hers', user: 'her', urls: ['example.com']),
      ];
      expect(plan(target, two, user: '', password: 'x').suggested, isNull);
    });

    test('in an app that says which page it shows, changes nothing itself', () {
      final items = [
        login('mine', urls: ['example.com']),
      ];
      final target = page('example.com', browser: false);
      final made = plan(target, items, password: 'x');
      expect(made.suggested, isNull);
      expect(made.choices.single.id, 'mine');
    });

    test('goes in the vault with where it was typed', () {
      VaultData made(FillTarget target) => SavePlan.login(
        target: target,
        name: SavePlan.nameFor(target, suffixes),
        username: 'me',
        password: 'secret',
        suffixes: suffixes,
      );
      final site = made(page('login.example.com'));
      expect(site.name, 'example.com');
      expect(site.urls, ['https://login.example.com']);
      expect(site.apps, isEmpty);
      // Offered at once where it was typed.
      expect(found(page('login.example.com'), [item('a', site)]), ['a']);
      final bank = made(app('com.bank'));
      expect(bank.name, 'Bank');
      expect(bank.urls, isEmpty);
      expect(found(app('com.bank'), [item('b', bank)]), ['b']);
      expect(made(page('192.168.1.1', scheme: 'http')).urls, [
        'http://192.168.1.1',
      ]);
    });

    test('linking keeps what is there, and is done once', () {
      const before = {
        'package': 'com.old',
        'cert': 'ee',
        'later': 'a field of another version',
      };
      final data = VaultData.login(name: 'x', urls: ['example.com']).copyWith({
        'apps': [before],
      });
      expect(page('www.example.com').link(data, suffixes), isEmpty);
      final linked = data.copyWith(app('com.bank').link(data, suffixes));
      expect((linked.fields['apps'] as List).first, before);
      expect(linked.apps.map((a) => a.package), ['com.old', 'com.bank']);
      expect(app('com.bank').link(linked, suffixes), isEmpty);
    });
  });

  test('what Android sends', () {
    const typed = {
      'mode': 'save',
      'package': 'com.bank',
      'cert': 'cc',
      'username': 'me',
      'password': 'secret',
    };
    final request = FillRequest.parse(typed)!;
    expect(request.typed, (username: 'me', password: 'secret'));
    expect('$request', isNot(contains('secret')));
    // The process was stopped, what was typed with it: not a filling.
    expect(FillRequest.parse({...typed, 'password': null}), isNull);
    expect(FillRequest.parse({...typed, 'mode': 'fill'})!.typed, isNull);
    expect(FillRequest.parse(null), isNull);
    expect(FillRequest.parse({'mode': 'fill'}), isNull);
    expect(
      FillRequest.parse({'mode': 'fill', 'package': 'a', 'host': 'a b'}),
      isNull,
    );
  });
}
