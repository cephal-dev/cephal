import 'dart:io';

import 'package:Cephal/components/vault/vault_fill_page.dart';
import 'package:Cephal/components/vault/vault_fill_settings.dart';
import 'package:Cephal/components/vault/vault_page.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/theme/theme_config.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/fill/fill_host.dart';
import 'package:Cephal/vault/fill/fill_service.dart';
import 'package:Cephal/vault/fill/site.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_item.dart';
import 'package:Cephal/vault/vault_kdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/support.dart';
import '../memory_secret_store.dart';

/// The vault over an app or a browser: a login filled, or saved (vault design
/// §8.2), on a phone's screen.
class _Host implements FillHost {
  ({String username, String password})? filled;
  String? message;
  var closed = false;
  var appOpened = false;

  @override
  void Function(FillRequest? request)? onRequest;

  @override
  Future<FillRequest?> first() async => null;

  @override
  Future<void> fill({
    required String username,
    required String password,
  }) async => filled = (username: username, password: password);

  @override
  Future<void> close({String? message}) async {
    closed = true;
    this.message = message;
  }

  @override
  Future<void> openApp() async => appOpened = true;

  @override
  Future<void> release() async {}
}

class _Phone extends FillService {
  FillStatus? now = (on: false, chrome: false);
  final opened = <String>[];

  @override
  Future<FillStatus?> status() async => now;

  @override
  Future<bool> choose() async {
    opened.add('phone');
    now = (on: true, chrome: now?.chrome);
    return true;
  }

  @override
  Future<bool> openChrome() async {
    opened.add('chrome');
    now = (on: true, chrome: true);
    return true;
  }

  @override
  Future<void> stop() async => now = (on: false, chrome: now?.chrome);
}

const _code = '482913';
const _site = {
  'package': 'com.android.chrome',
  'label': 'Chrome',
  'cert': 'aa',
  'browser': true,
  'host': 'login.example.com',
  'scheme': 'https',
  'page': 'login.example.com',
};
const _bank = {
  'package': 'com.bank',
  'label': 'My Bank',
  'cert': 'cc',
  'browser': false,
  'host': '',
};

late Database db;
late MemorySecretStore store;
late Vault vault;
late _Host host;
LastFill? last;

Map<String, Object?> _fill(
  Map<String, Object?> where, {
  bool username = true,
  bool password = true,
}) => {
  ...where,
  'mode': 'fill',
  'wantsUsername': username,
  'wantsPassword': password,
};

Map<String, Object?> _typed(
  Map<String, Object?> where,
  String username,
  String password,
) => {...where, 'mode': 'save', 'username': username, 'password': password};

Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  sqfliteFfiInit();
  final suffixes = PublicSuffixes.parse(
    File(PublicSuffixes.asset).readAsStringSync(),
  );

  Future<void> start(WidgetTester tester, {bool guards = true}) async {
    SharedPreferences.setMockInitialValues({'vault.sheet_done': true});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    last = null;
    await tester.runAsync(() async {
      db = await openTestDatabase();
      final identity = await DeviceIdentity.load(MemoryKeyStore());
      store = MemorySecretStore(guards: guards);
      vault = Vault(
        database: () async => db,
        deviceName: () => 'Phone',
        identity: () async => identity,
        keys: DeviceKeys(
          store: store,
          kdf: const VaultKdf(memory: 19 * 1024, iterations: 2),
        ),
      );
      await vault.create(
        guards ? const KeepWithDevice() : const KeepWithCode(_code),
      );
    });
  }

  Future<void> wrap(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: AppTheme.lightTheme,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    );
    await settle(tester);
  }

  Future<void> show(
    WidgetTester tester,
    Map<String, Object?> request, {
    bool ready = true,
  }) async {
    host = _Host();
    await wrap(
      tester,
      VaultFillPage(
        vault: ready ? vault : null,
        request: FillRequest.parse(request)!,
        suffixes: suffixes,
        host: host,
        last: last,
        onFilled: (value) => last = value,
      ),
    );
  }

  Future<String> add(
    WidgetTester tester,
    String name, {
    String username = 'me',
    String password = 'secret',
    List<String> urls = const [],
  }) async =>
      (await tester.runAsync(
        () => vault.add(
          VaultData.login(
            name: name,
            username: username,
            password: password,
            urls: urls,
          ),
        ),
      ))!;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    await settleUntil(tester, done);
    expect(done(), isTrue);
  }

  Future<void> end(WidgetTester tester) async {
    await closeApp(tester);
    vault.dispose();
    await tester.runAsync(db.close);
    expect(tester.takeException(), isNull);
  }

  testWidgets('the only login of a site is filled once the phone knows its '
      'user', (tester) async {
    await start(tester);
    await add(tester, 'Example', urls: ['example.com']);
    await add(tester, 'Other', urls: ['example.org']);
    vault.lock();
    await show(tester, _fill(_site));
    await until(tester, () => host.filled != null);
    expect(host.filled, (username: 'me', password: 'secret'));
    expect(find.text('Example'), findsNothing, reason: 'nothing stays shown');

    // Asked again for the same: it was not the right one, the user chooses.
    await show(tester, _fill(_site));
    expect(host.filled, isNull);
    expect(find.text('Example'), findsOneWidget);
    expect(find.text('Other'), findsOneWidget);
    await tap(tester, _key('vault-fill-close'));
    expect(host.closed, isTrue);
    expect(host.filled, isNull);
    await end(tester);
  });

  testWidgets('the user the phone does not know gets nothing', (tester) async {
    await start(tester);
    await add(tester, 'Example', urls: ['example.com']);
    vault.lock();
    store.recognised = false;
    await show(tester, _fill(_site));
    expect(host.filled, isNull);
    expect(find.text('Example'), findsNothing);
    expect(find.text('The vault is locked'), findsOneWidget);
    store.recognised = true;
    await tap(tester, _key('vault-unlock'));
    await until(tester, () => host.filled != null);
    await end(tester);
  });

  testWidgets('a vault with a code asks for it', (tester) async {
    await start(tester, guards: false);
    await add(tester, 'Example', urls: ['example.com']);
    vault.lock();
    await show(tester, _fill(_site));
    await tester.enterText(_key('vault-code'), _code);
    await tap(tester, _key('vault-unlock'));
    await until(tester, () => host.filled != null);
    await end(tester);
  });

  testWidgets('two logins: one is chosen, and the password page follows', (
    tester,
  ) async {
    await start(tester);
    await add(tester, 'Mine', urls: ['example.com']);
    final hers = await add(
      tester,
      'Hers',
      username: 'her',
      password: 'hers',
      urls: ['example.com'],
    );
    await show(tester, _fill(_site, password: false));
    expect(host.filled, isNull);
    expect(find.text('For login.example.com'), findsOneWidget);
    await tap(tester, _key('vault-fill-$hers'));
    expect(host.filled?.username, 'her');
    // The next page of the site asks for the password alone.
    await show(tester, _fill(_site, username: false));
    await until(tester, () => host.filled != null);
    expect(host.filled?.password, 'hers');
    await end(tester);
  });

  testWidgets('a login of another site is given after a warning only', (
    tester,
  ) async {
    await start(tester);
    final id = await add(tester, 'Bank', urls: ['bank.com']);
    final fake = {..._site, 'host': 'bank.com.evil.net', 'page': 'evil.net'};
    await show(tester, _fill(fake));
    expect(find.text('Nothing in the vault for bank.com.evil.net'), findsOne);
    await tester.enterText(_key('vault-search'), 'nothing like it');
    await settle(tester);
    expect(_key('vault-fill-other-$id'), findsNothing);
    await tester.enterText(_key('vault-search'), 'bank');
    await settle(tester);
    await tap(tester, _key('vault-fill-other-$id'));
    expect(host.filled, isNull);
    expect(
      find.textContaining('A fake site can look like the real one'),
      findsOneWidget,
    );
    // Never remembered for a site that is not its own.
    expect(_key('vault-fill-link'), findsNothing);
    await tap(tester, find.text('Cancel'));
    expect(host.filled, isNull);
    await tap(tester, _key('vault-fill-other-$id'));
    await tap(tester, _key('vault-fill-once'));
    expect(host.filled?.password, 'secret');
    expect(vault.item(id)!.data.urls, ['bank.com']);
    await end(tester);
  });

  testWidgets('an app is linked to a login the first time', (tester) async {
    await start(tester);
    final id = await add(tester, 'Bank', urls: ['bank.com']);
    await show(tester, _fill(_bank));
    await tap(tester, _key('vault-fill-other-$id'));
    await tap(tester, _key('vault-fill-link'));
    await until(tester, () => host.filled != null);
    expect(vault.item(id)!.data.apps.single.name, 'My Bank');
    last = null;
    await show(tester, _fill(_bank));
    await until(tester, () => host.filled != null);
    // Another app that says it is this one.
    await show(tester, _fill({..._bank, 'cert': 'dd'}));
    expect(host.filled, isNull);
    await end(tester);
  });

  testWidgets('an app that says it shows a site is not believed', (
    tester,
  ) async {
    await start(tester);
    final id = await add(tester, 'Example', urls: ['example.com']);
    await show(tester, _fill({..._site, 'browser': false, 'label': 'Game'}));
    expect(host.filled, isNull);
    expect(_key('vault-fill-doubt'), findsOneWidget);
    expect(_key('vault-fill-$id'), findsNothing);
    expect(_key('vault-fill-other-$id'), findsOneWidget);
    await end(tester);
  });

  testWidgets('a new login is saved, then offered where it was typed', (
    tester,
  ) async {
    await start(tester);
    vault.lock();
    await show(tester, _typed(_site, 'me@example.com', 'typed'));
    await until(tester, () => _key('vault-fill-save').evaluate().isNotEmpty);
    expect(find.text('Password typed for login.example.com'), findsOneWidget);
    expect(find.text('example.com'), findsOneWidget, reason: 'its name');
    await tap(tester, _key('vault-fill-save'));
    await until(tester, () => host.closed);
    expect(host.message, 'example.com is in the vault');
    final data = vault.items.single.data;
    expect(data.username, 'me@example.com');
    expect(data.password, 'typed');
    expect(data.urls, ['https://login.example.com']);
    // Signing in again with it asks nothing.
    await show(tester, _typed(_site, 'me@example.com', 'typed'));
    expect(host.message, 'Already in the vault');
    await end(tester);
  });

  testWidgets('a password changed updates its login, and keeps the old one', (
    tester,
  ) async {
    await start(tester);
    final id = await add(tester, 'Example', urls: ['example.com']);
    await show(tester, _typed(_site, 'me', 'changed'));
    expect(find.text('Update “Example”'), findsOneWidget);
    expect(_key('vault-fill-name'), findsNothing);
    await tap(tester, _key('vault-fill-save'));
    await until(tester, () => host.closed);
    expect(host.message, 'Example is up to date in the vault');
    expect(vault.items, hasLength(1));
    expect(vault.item(id)!.data.password, 'changed');
    expect(vault.item(id)!.passwordHistory.single.password, 'secret');

    // Another account of the same site is a new login.
    await show(tester, _typed(_site, 'her', 'hers'));
    expect(_key('vault-fill-name'), findsOneWidget);
    await tester.enterText(_key('vault-fill-name'), 'Hers');
    await tap(tester, _key('vault-fill-save'));
    await until(tester, () => host.closed);
    expect(vault.items.map((i) => i.data.name), ['Example', 'Hers']);
    await end(tester);
  });

  testWidgets('refused, nothing is saved', (tester) async {
    await start(tester);
    await show(tester, _typed(_site, 'me', 'typed'));
    await tap(tester, _key('vault-fill-close'));
    expect(host.closed, isTrue);
    expect(host.message, isNull);
    expect(vault.items, isEmpty);
    await end(tester);
  });

  testWidgets('no vault, or an app to open first: it says so', (tester) async {
    await start(tester);
    await show(tester, _fill(_site), ready: false);
    expect(find.textContaining('Open Cephal once'), findsOneWidget);
    await tap(tester, _key('vault-fill-app'));
    expect(host.appOpened, isTrue);
    expect(host.closed, isTrue);
    await end(tester);
  });

  testWidgets('every screen fits a small phone, the keyboard up', (
    tester,
  ) async {
    await start(tester);
    await add(
      tester,
      'A name that is much too long for one line',
      urls: ['example.com'],
    );
    tester.view.physicalSize = const Size(320, 560);
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await show(tester, _typed(_site, 'me', 'changed'));
    await tap(tester, _key('vault-fill-new'));
    await tester.scrollUntilVisible(
      _key('vault-fill-save'),
      80,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    await show(tester, _fill({..._site, 'browser': false}));
    expect(tester.takeException(), isNull);
    await end(tester);
  });

  testWidgets('the vault offers it once, and the page leads to both settings', (
    tester,
  ) async {
    await start(tester);
    final phone = _Phone();
    FillService.instance = phone;
    addTearDown(() => FillService.instance = const FillService());
    await wrap(tester, VaultPage(vault: vault));
    await until(tester, () => _key('vault-fill-offer').evaluate().isNotEmpty);
    await tap(tester, _key('vault-fill-offer-yes'));
    expect(_key('vault-fill-ready'), findsNothing);
    await tap(tester, _key('vault-fill-step-1'));
    // Back from the phone's settings.
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(tester);
    expect(_key('vault-fill-step-1'), findsNothing, reason: 'done');
    await tap(tester, _key('vault-fill-step-2'));
    expect(phone.opened, ['phone', 'chrome']);
    await wrap(tester, VaultFillSettingsPage(vault: vault));
    expect(_key('vault-fill-ready'), findsOneWidget);
    await tap(tester, _key('vault-fill-stop'));
    expect(_key('vault-fill-step-1'), findsOneWidget);
    // Offered once.
    await wrap(tester, VaultPage(vault: vault));
    expect(_key('vault-fill-offer'), findsNothing);
    await end(tester);
  });
}
