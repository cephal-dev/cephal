import 'package:Cephal/components/vault/vault_page.dart';
import 'package:Cephal/components/vault/vault_sheet_page.dart';
import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/sync_peers.dart';
import 'package:Cephal/sync/sync_model.dart';
import 'package:Cephal/theme/theme_config.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/sheet_photo.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_auto_lock.dart';
import 'package:Cephal/vault/vault_clipboard.dart';
import 'package:Cephal/vault/vault_header.dart';
import 'package:Cephal/vault/vault_item.dart';
import 'package:Cephal/vault/vault_kdf.dart';
import 'package:Cephal/vault/vault_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/support.dart';
import 'memory_secret_store.dart';

/// The screens of the vault (vault design §7.1), on a phone's screen.
late Database db;
late MemorySecretStore store;
late DeviceIdentity identity;
late Vault vault;
late DateTime now;
String? clipboard;

const _code = '482913';

Future<void> _start(WidgetTester tester, {bool guards = false}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  now = DateTime.now();
  await tester.runAsync(() async {
    db = await openTestDatabase();
    identity = await DeviceIdentity.load(MemoryKeyStore());
    store = MemorySecretStore(guards: guards);
    // Here: its queue would wait for the clock of the test otherwise.
    vault = Vault(
      database: () async => db,
      deviceName: () => 'Computer',
      identity: () async => identity,
      keys: DeviceKeys(
        store: store,
        kdf: const VaultKdf(memory: 19 * 1024, iterations: 2),
      ),
    );
  });
}

Future<void> _show(WidgetTester tester, {String search = ''}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: Text('Home')),
    ),
  );
  final navigator = tester.state<NavigatorState>(find.byType(Navigator));
  navigator.push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: VaultFrame.route),
      builder: (_) => VaultPage(vault: vault, search: search),
    ),
  );
  await settle(tester);
}

Future<void> _end(WidgetTester tester) async {
  await tester.pump(VaultClipboard.clearAfter);
  await closeApp(tester);
  vault.dispose();
  await tester.runAsync(db.close);
  expect(tester.takeException(), isNull);
}

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settle(tester);
}

Future<void> _wait(WidgetTester tester, Finder finder) async {
  await settleUntil(tester, () => finder.evaluate().isNotEmpty);
  await settle(tester);
  expect(finder, findsWidgets);
}

/// The vault made and open, its sheet put away.
Future<RecoveryKey> _made(WidgetTester tester) async {
  late RecoveryKey recovery;
  await tester.runAsync(() async {
    recovery = await vault.create(const KeepWithCode(_code));
  });
  return recovery;
}

void main() {
  sqfliteFfiInit();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    clipboard = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String?;
          }
          if (call.method == 'Clipboard.getData') return {'text': clipboard};
          return null;
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  testWidgets(
    'made on a computer: a code, the sheet, a part of it typed back',
    (tester) async {
      await _start(tester);
      await _show(tester);
      await _tap(tester, _key('vault-create'));
      // Too short, then not the same.
      await tester.enterText(_key('vault-new-code'), '123');
      await _tap(tester, _key('vault-new-code-ok'));
      expect(find.text('At least 6 characters'), findsOneWidget);
      await tester.enterText(_key('vault-new-code'), _code);
      await tester.enterText(_key('vault-new-code-again'), '482914');
      await _tap(tester, _key('vault-new-code-ok'));
      expect(find.text('The two codes are not the same'), findsOneWidget);
      await tester.enterText(_key('vault-new-code-again'), _code);
      await _tap(tester, _key('vault-new-code-ok'));

      await _wait(tester, _key('vault-sheet-key'));
      final page = tester.widget<VaultSheetPage>(find.byType(VaultSheetPage));
      final groups = '${page.recovery}'.split('-');
      for (final group in groups.toSet()) {
        expect(find.text(group), findsWidgets);
      }
      await _tap(tester, _key('vault-sheet-done'));
      expect(_key('vault-sheet-key'), findsNothing, reason: 'nothing to copy');
      final asked = List.generate(7, (i) => i).firstWhere(
        (i) =>
            find.text('Type group ${i + 1} of the key.').evaluate().isNotEmpty,
      );
      await tester.enterText(_key('vault-sheet-group'), 'ZZZZ');
      await _tap(tester, _key('vault-sheet-check'));
      expect(find.text('That is not what the sheet says'), findsOneWidget);
      await tester.enterText(
        _key('vault-sheet-group'),
        ' ${groups[asked].toLowerCase()}',
      );
      await _tap(tester, _key('vault-sheet-check'));

      expect(find.text('Nothing in the vault yet'), findsOneWidget);
      expect(_key('vault-sheet-missing'), findsNothing);
      expect(find.text('This vault is only on this device.'), findsOneWidget);
      await _end(tester);
    },
  );

  testWidgets('the sheet put off is asked for on the page, until it is made', (
    tester,
  ) async {
    await _start(tester, guards: true);
    await _show(tester);
    // A phone that knows its user asks for no code.
    await _tap(tester, _key('vault-create'));
    await _wait(tester, _key('vault-sheet-key'));
    await _tap(tester, _key('vault-sheet-later'));
    expect(vault.way, UnlockWay.device);
    expect(_key('vault-sheet-missing'), findsOneWidget);
    await _tap(tester, find.text('Make the sheet'));
    await _wait(tester, _key('vault-sheet-key'));
    await _tap(tester, _key('vault-sheet-later'));
    expect(_key('vault-sheet-missing'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('a password added, seen, copied for 30 seconds, changed, '
      'deleted and taken back', (tester) async {
    await _start(tester);
    await _made(tester);
    await _show(tester);
    await _tap(tester, _key('vault-add'));
    await _tap(tester, _key('vault-add-login'));
    final proposed =
        tester.widget<TextField>(_key('vault-field-password')).controller!.text;
    expect(proposed, hasLength(20));
    await _tap(tester, _key('vault-save'));
    expect(find.text('Give it a name'), findsOneWidget);
    await tester.enterText(_key('vault-field-name'), 'Energy');
    await tester.enterText(_key('vault-field-username'), 'me@example.com');
    await tester.enterText(_key('vault-field-urls'), 'example.com');
    await tester.enterText(_key('vault-field-totp'), 'not one');
    await _tap(tester, _key('vault-save'));
    expect(find.text('This is not such a secret'), findsOneWidget);
    await tester.enterText(_key('vault-field-totp'), 'JBSW Y3DP EHPK 3PXP');
    await _tap(tester, _key('vault-save'));
    await _wait(tester, find.text('Energy'));
    expect(vault.items.single.data.password, proposed);
    expect(vault.items.single.data.urls, ['example.com']);

    await _tap(tester, find.text('Energy'));
    expect(find.text(proposed), findsNothing);
    await _tap(tester, _key('vault-show-password'));
    expect(find.text(proposed), findsOneWidget);
    await _tap(tester, _key('vault-copy-password'));
    expect(clipboard, proposed);
    await tester.pump(VaultClipboard.clearAfter);
    await settle(tester);
    expect(clipboard, '');
    await _tap(tester, _key('vault-copy-totp'));
    expect(clipboard, matches(RegExp(r'^\d{6}$')));
    // Something else was copied since: it stays.
    clipboard = 'mine';
    await tester.pump(VaultClipboard.clearAfter);
    await settle(tester);
    expect(clipboard, 'mine');

    await _tap(tester, _key('vault-edit'));
    await tester.enterText(_key('vault-field-password'), 'my own');
    await _tap(tester, _key('vault-save'));
    await _wait(tester, _key('vault-history'));
    expect(vault.items.single.data.password, 'my own');
    await _tap(tester, _key('vault-history'));
    expect(find.text(proposed), findsOneWidget);

    await _tap(tester, _key('vault-delete'));
    await _wait(tester, find.text('Nothing in the vault yet'));
    expect(vault.trash, hasLength(1));
    await _tap(tester, find.text('Undo'));
    await _wait(tester, find.text('Energy'));
    await _end(tester);
  });

  testWidgets('the search looks at names, users and sites, not at secrets', (
    tester,
  ) async {
    await _start(tester);
    await _made(tester);
    await tester.runAsync(() async {
      await vault.add(
        VaultData.login(name: 'Bank', username: 'zoe', password: 'tulip'),
      );
      await vault.add(
        VaultData.login(name: 'Post', urls: const ['letters.example']),
      );
    });
    await _show(tester);
    for (final (typed, found) in [
      ('ban', 'Bank'),
      ('ZOE', 'Bank'),
      ('letters', 'Post'),
    ]) {
      await tester.enterText(_key('vault-search'), typed);
      await tester.pump();
      expect(find.byType(ListTile), findsOneWidget);
      expect(find.text(found), findsOneWidget);
    }
    await tester.enterText(_key('vault-search'), 'tulip');
    await tester.pump();
    expect(find.text('Nothing found'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('locked from any of its pages, it shows nothing more; a wrong '
      'code, then the right one', (tester) async {
    await _start(tester);
    await _made(tester);
    await tester.runAsync(
      () => vault.add(VaultData.login(name: 'Bank', password: 'tulip')),
    );
    await _show(tester);
    await _tap(tester, find.text('Bank'));
    await _tap(tester, _key('vault-edit'));
    await tester.enterText(_key('vault-field-name'), 'Changed');
    await tester.pump();
    vault.lock();
    await settle(tester);
    expect(find.text('The vault is locked'), findsOneWidget);
    expect(find.text('Changed'), findsNothing);
    expect(find.text('Bank'), findsNothing);

    await tester.enterText(_key('vault-code'), '000000');
    await tester.tap(_key('vault-unlock'));
    await _wait(tester, find.text('Wrong code'));
    await tester.enterText(_key('vault-code'), _code);
    await tester.tap(_key('vault-unlock'));
    await _wait(tester, find.text('Bank'));
    await _tap(tester, _key('vault-lock'));
    expect(find.text('The vault is locked'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('too many wrong codes: the field waits', (tester) async {
    await _start(tester);
    await _made(tester);
    vault.lock();
    await tester.runAsync(() async {
      for (var i = 0; i < 5; i++) {
        await vault
            .unlockWithCode('000000')
            .then((_) {}, onError: (Object _) {});
      }
    });
    await _show(tester);
    await _wait(tester, find.textContaining('Too many wrong codes'));
    expect(tester.widget<TextField>(_key('vault-code')).enabled, isFalse);
    await _end(tester);
  });

  testWidgets('a phone asks by itself, once; a refusal leaves the button', (
    tester,
  ) async {
    await _start(tester, guards: true);
    await tester.runAsync(() => vault.create(const KeepWithDevice()));
    vault.lock();
    store.recognised = false;
    await _show(tester);
    expect(find.text('The vault is locked'), findsOneWidget);
    store.recognised = true;
    await settle(tester);
    expect(vault.state, VaultState.locked, reason: 'not asked again');
    await _tap(tester, _key('vault-unlock'));
    expect(find.text('Nothing in the vault yet'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('the vault of another device: asked for, or opened with the '
      'sheet and kept behind a code', (tester) async {
    await _start(tester);
    final recovery = await _made(tester);
    vault.lock();
    // Another device: its keyring knows nothing.
    store.values.clear();
    await _show(tester);
    expect(find.text('Your vault is on another device'), findsOneWidget);
    await _tap(tester, _key('vault-ask'));
    expect(find.text('Waiting for your other device'), findsOneWidget);

    await tester.tap(_key('vault-use-sheet'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(_key('vault-sheet-typed'), 'AAAA');
    await tester.tap(_key('vault-sheet-ok'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('A letter is wrong or missing'), findsOneWidget);
    await tester.enterText(
      _key('vault-sheet-typed'),
      '${RecoveryKey(Uint8List(16))}',
    );
    await tester.tap(_key('vault-sheet-ok'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('This key does not open this vault'), findsOneWidget);
    await tester.enterText(
      _key('vault-sheet-typed'),
      '$recovery'.toLowerCase(),
    );
    await tester.tap(_key('vault-sheet-ok'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(_key('vault-new-code'), 'another one');
    await tester.enterText(_key('vault-new-code-again'), 'another one');
    await tester.tap(_key('vault-new-code-ok'));
    await settleUntil(tester, () => vault.way == UnlockWay.code);
    await settle(tester);
    expect(find.text('Nothing in the vault yet'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('another device asks: allowed from the page', (tester) async {
    await _start(tester);
    await _made(tester);
    late DeviceIdentity phone;
    await tester.runAsync(() async {
      phone = await DeviceIdentity.load(MemoryKeyStore());
      await SyncPeers(db).add(phone.id, 'My phone', phone.publicKey);
      final id = (await VaultStore(db).vaults()).single;
      await VaultStore(db).writeAccess(id, phone.id, {
        'kind': 'request',
        'device': phone.id,
        'at': DateTime.now().millisecondsSinceEpoch,
      });
    });
    await _show(tester);
    expect(find.text('My phone asks to open the vault'), findsOneWidget);
    await _tap(tester, _key('vault-allow'));
    expect(find.text('My phone asks to open the vault'), findsNothing);
    final access =
        (await tester.runAsync(
          () async =>
              VaultStore(db).access((await VaultStore(db).vaults()).single),
        ))!.single;
    expect(access.content['kind'], 'grant');
    expect(access.content['to'], phone.id);
    await _end(tester);
  });

  testWidgets('a paired device with an older Cephal is to be updated first', (
    tester,
  ) async {
    await _start(tester);
    await tester.runAsync(() async {
      await SyncPeers(db).add('old', 'Old phone', Uint8List(32));
      await SyncModel.recordPeer(db, 'old', 8);
    });
    await _show(tester);
    expect(find.textContaining('Old phone'), findsOneWidget);
    expect(tester.widget<VaultButton>(_key('vault-create')).onPressed, isNull);
    await tester.runAsync(() => SyncModel.recordPeer(db, 'old', 9));
    await closeApp(tester);
    await _show(tester);
    expect(_key('vault-outdated'), findsNothing);
    await _end(tester);
  });

  testWidgets('without a keyring, it says so', (tester) async {
    await _start(tester);
    await _made(tester);
    vault.lock();
    store.broken = true;
    await tester.runAsync(
      () => vault.reload().then((_) {}, onError: (Object _) {}),
    );
    final again = Vault(
      database: () async => db,
      deviceName: () => 'Computer',
      identity: () async => identity,
      keys: vault.keys,
    );
    vault.dispose();
    vault = again;
    await _show(tester);
    expect(find.textContaining('no open keyring'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('two passwords saved apart: the choice is offered', (
    tester,
  ) async {
    await _start(tester);
    await _made(tester);
    // The same vault as another device had it before the change.
    late Vault phone;
    await tester.runAsync(() async {
      phone = Vault(
        database: () async => db,
        deviceName: () => 'Phone',
        identity: () async => identity,
        keys: vault.keys,
      );
      final id = await vault.add(
        VaultData.login(name: 'Bank', password: 'one'),
      );
      await phone.reload();
      await phone.unlockWithCode(_code);
      await phone.change(id, {'password': 'three'});
      await vault.change(id, {'password': 'two'});
      await vault.reload();
    });
    await _show(tester);
    await _tap(tester, find.text('Bank'));
    expect(
      find.textContaining('Another password was saved on Phone'),
      findsOneWidget,
    );
    expect(find.text('three'), findsOneWidget);
    await _tap(tester, find.text('Use it'));
    expect(vault.items.single.data.password, 'three');
    expect(_key('vault-other'), findsNothing);
    phone.dispose();
    await _end(tester);
  });

  testWidgets('it locks after 5 minutes without use, and not before', (
    tester,
  ) async {
    await _start(tester);
    await _made(tester);
    final auto = VaultAutoLock(vault, clock: () => now)..touch();
    await _show(tester);
    Future<void> pass(Duration time) async {
      now = now.add(time);
      await tester.pump(time);
    }

    await pass(const Duration(minutes: 4));
    await tester.tapAt(const Offset(200, 600));
    await pass(const Duration(minutes: 4));
    expect(vault.state, VaultState.open);
    await pass(const Duration(minutes: 1, seconds: 1));
    await settle(tester);
    expect(vault.state, VaultState.locked);
    expect(find.text('The vault is locked'), findsOneWidget);

    // Left while it was open: the time counts all the same.
    await tester.runAsync(() => vault.unlockWithCode(_code));
    await settle(tester);
    now = now.add(const Duration(minutes: 10));
    auto.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await settle(tester);
    expect(vault.state, VaultState.locked);
    auto.dispose();
    await _end(tester);
  });

  testWidgets('the time before it locks is a setting, taken at once', (
    tester,
  ) async {
    addTearDown(() => VaultAutoLock.after.value = const Duration(minutes: 5));
    await _start(tester);
    await _made(tester);
    final auto = VaultAutoLock(vault, clock: () => now)..touch();
    await _show(tester);
    await _tap(tester, _key('vault-settings'));
    expect(find.text('After 5 minutes'), findsOneWidget);
    await _tap(tester, _key('vault-auto-lock'));
    await _tap(tester, find.text('After 1 minute'));
    expect(find.text('After 1 minute'), findsOneWidget);
    now = now.add(const Duration(seconds: 61));
    await tester.pump(const Duration(seconds: 61));
    await settle(tester);
    expect(vault.state, VaultState.locked);
    VaultAutoLock.after.value = const Duration(minutes: 5);
    await tester.runAsync(VaultAutoLock.load);
    expect(VaultAutoLock.after.value, const Duration(minutes: 1));
    auto.dispose();
    await _end(tester);
  });

  testWidgets('opened on the words of the search of the app', (tester) async {
    await _start(tester);
    await _made(tester);
    await tester.runAsync(() async {
      await vault.add(VaultData.login(name: 'Bank', password: 'p'));
      await vault.add(VaultData.login(name: 'Train', password: 'q'));
      vault.lock();
    });
    await _show(tester, search: 'bank');
    await tester.enterText(_key('vault-code'), _code);
    await tester.tap(_key('vault-unlock'));
    await settleUntil(tester, () => vault.state == VaultState.open);
    await settle(tester);
    expect(find.text('Bank'), findsOneWidget);
    expect(find.text('Train'), findsNothing);
    // Locked after that, the words go with the rest.
    vault.lock();
    await tester.runAsync(() => vault.unlockWithCode(_code));
    await settle(tester);
    expect(find.text('Train'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('the sheet read by the camera of a phone', (tester) async {
    var photo = <String?>[];
    SheetPhoto.takeForTesting = () async => photo.removeAt(0);
    addTearDown(() => SheetPhoto.takeForTesting = null);
    await _start(tester);
    final recovery = await _made(tester);
    vault.lock();
    await _show(tester);
    await _tap(tester, _key('vault-use-sheet'));
    final groups = '$recovery'.split('-');
    final wrong = groups[0][0] == 'A' ? 'B' : 'A';
    String page(List<String> groups) =>
        'Recovery sheet - Cephal vault\nThis key opens it.\n'
        '${groups.take(4).join(' - ')}\n${groups.skip(4).join(' - ')}\n'
        'Made on 24 December 2026.';
    photo = [
      null,
      'A cat, and nothing else',
      page(['$wrong${groups[0].substring(1)}', ...groups.skip(1)]),
      page(groups),
    ];
    await _tap(tester, _key('vault-sheet-photo'));
    await _tap(tester, _key('vault-sheet-photo'));
    expect(find.textContaining('could not be read'), findsOneWidget);
    await _tap(tester, _key('vault-sheet-photo'));
    expect(find.textContaining('one of them is wrong'), findsOneWidget);
    await _tap(tester, _key('vault-sheet-photo'));
    await settleUntil(tester, () => vault.state == VaultState.open);
    expect(vault.state, VaultState.open);
    await _end(tester);
  });

  testWidgets('two vaults made apart: joined from the page, then one sheet', (
    tester,
  ) async {
    await _start(tester);
    // The older one, of another device.
    late RecoveryKey sheet;
    late Vault other;
    await tester.runAsync(() async {
      final away = await DeviceIdentity.load(MemoryKeyStore());
      other = Vault(
        database: () async => db,
        deviceName: () => 'Phone',
        identity: () async => away,
        keys: DeviceKeys(
          store: MemorySecretStore(),
          kdf: const VaultKdf(memory: 19 * 1024, iterations: 2),
        ),
      );
      sheet = await other.create(const KeepWithCode(_code));
      await other.add(VaultData.login(name: 'Old', password: 'p'));
      // This device's, made before it saw the other.
      final own = await VaultHeader.create(vaultId: 'newer');
      await VaultStore(db).writeHeader(own.header);
      await db.update(
        'block',
        {'created_at': DateTime.now().millisecondsSinceEpoch + 1000},
        where: 'id = ?',
        whereArgs: ['newer'],
      );
      await vault.keys.keepWithCode('newer', own.key, _code);
      await vault.reload();
      await vault.unlockWithCode(_code);
      await vault.add(VaultData.login(name: 'New', password: 'q'));
    });
    await _show(tester);
    expect(find.text('Old'), findsNothing);
    expect(_key('vault-two'), findsOneWidget);
    await _tap(tester, _key('vault-join'));
    expect(find.textContaining('open the vault on the other'), findsOneWidget);
    expect(_key('vault-join'), findsNothing);

    await _tap(tester, _key('vault-join-sheet'));
    await tester.enterText(_key('vault-sheet-typed'), '$sheet');
    await _tap(tester, _key('vault-sheet-ok'));
    await _wait(tester, _key('vault-new-code'));
    await tester.enterText(_key('vault-new-code'), _code);
    await tester.enterText(_key('vault-new-code-again'), _code);
    await tester.tap(_key('vault-new-code-ok'));
    await _wait(tester, _key('vault-joined-keep'));
    await _tap(tester, _key('vault-joined-keep'));
    expect(find.text('Old'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(_key('vault-two'), findsNothing);
    expect(_key('vault-sheet-missing'), findsNothing);
    other.dispose();
    await _end(tester);
  });
}
