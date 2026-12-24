import 'dart:io';

import 'package:Cephal/editor/blocks/secret.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/editor/slash_commands.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/export/item_export.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/theme/theme_config.dart';
import 'package:Cephal/utils/markdown_exporter.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_clipboard.dart';
import 'package:Cephal/vault/vault_item.dart';
import 'package:Cephal/vault/vault_kdf.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/support.dart';
import 'memory_secret_store.dart';

/// A secret of the vault in a note (`/secret`, vault design §7.2).
late Database db;
late Directory dir;
late MemorySecretStore store;
late Vault vault;
late String wifi;
String? clipboard;

const _code = '482913';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settle(tester);
}

/// A note with a line, and the vault with one item, locked.
Future<void> _start(WidgetTester tester, {bool guards = false}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  store = MemorySecretStore(guards: guards);
  await tester.runAsync(() async {
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
    final identity = await DeviceIdentity.load(MemoryKeyStore());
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
    wifi = await vault.add(VaultData.note(name: 'Wi-Fi', note: 'hunter2'));
    vault.lock();
    await insertBlock(db, 'n', 'note', 'Holidays');
    await insertBlock(db, 't', 'heading1', 'Holidays', parentId: 'n', order: 0);
    await insertBlock(db, 'p', 'paragraph', 'The house', parentId: 'n');
  });
  Vault.current = vault;
  final note = blockNode('n', BlockType.note, 'Holidays', 0);
  note.children!
    ..add(blockNode('t', BlockType.heading1, 'Holidays', 0, parentId: 'n'))
    ..add(blockNode('p', BlockType.paragraph, 'The house', 1, parentId: 'n'));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: Text('Home')),
    ),
  );
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .push(MaterialPageRoute<void>(builder: (_) => Editor(node: note)));
  await settle(tester);
}

/// Types `/secret` at the end of the line, and chooses the command.
Future<void> _command(WidgetTester tester) async {
  final field = find.byType(TextField).at(1);
  await tester.tap(field);
  await tester.pump();
  await tester.enterText(field, 'The house /secret');
  await settle(tester);
  await tester.tap(find.text('A password or a code, kept in the vault'));
  await settle(tester);
}

Future<void> _typeCode(WidgetTester tester) async {
  await tester.enterText(_key('vault-code'), _code);
  await tester.tap(_key('vault-unlock'));
  await settleUntil(tester, () => vault.state == VaultState.open);
  await settle(tester);
}

Future<void> _end(WidgetTester tester) async {
  await tester.pump(VaultClipboard.clearAfter);
  await closeApp(tester);
  Vault.current = null;
  vault.dispose();
  await tester.runAsync(db.close);
  expect(tester.takeException(), isNull);
}

Future<List<Map<String, Object?>>> _saved(WidgetTester tester) async =>
    (await tester.runAsync(
      () => db.rawQuery(
        "SELECT b.id, c.content FROM block b JOIN block_content c "
        "ON c.block_id = b.id WHERE b.type = 'vaultRef'",
      ),
    ))!;

void main() {
  sqfliteFfiInit();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = Directory.systemTemp.createTempSync('cephal_secret_');
    AttachmentStore.instance = AttachmentStore('${dir.path}/data');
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

  tearDown(() {
    Vault.current = null;
    BlockDatabase.useDatabaseForTesting(null);
    dir.deleteSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('the command is found by the words people type', () {
    final l10n = lookupAppLocalizations(const Locale('fr'));
    for (final typed in ['secret', 'mot de', 'coffre', 'password']) {
      expect(
        SlashCommand.filter(typed, l10n).map((c) => c.type),
        contains(BlockType.vaultRef),
        reason: typed,
      );
    }
  });

  testWidgets('chosen in the vault, shown, copied, hidden when it locks; the '
      'note holds its id only', (tester) async {
    await _start(tester);
    await _command(tester);
    // Locked: the code, over the note.
    await _typeCode(tester);
    await tester.tap(_key('secret-pick-$wifi'));
    await settle(tester);

    expect(find.byType(SecretCard), findsOneWidget);
    expect(find.text('Wi-Fi'), findsOneWidget);
    expect(find.text('hunter2'), findsNothing);
    await _tap(tester, _key('secret-show'));
    expect(find.text('hunter2'), findsOneWidget);
    await _tap(tester, _key('secret-copy'));
    expect(clipboard, 'hunter2');

    vault.lock();
    await settle(tester);
    expect(find.text('hunter2'), findsNothing);
    expect(find.text('Wi-Fi'), findsNothing);
    expect(find.text('Secret in the vault'), findsOneWidget);
    expect(find.byType(Editor), findsOneWidget);

    // Asked for again: the code, then what was asked.
    await tester.ensureVisible(_key('secret-show'));
    await tester.tap(_key('secret-show'));
    await settle(tester);
    await _typeCode(tester);
    expect(find.text('hunter2'), findsOneWidget);

    // The page of the item, from the note: locked, it leaves the note there.
    await _tap(tester, _key('secret-details'));
    expect(_key('vault-edit'), findsOneWidget);
    vault.lock();
    await settle(tester);
    expect(_key('vault-edit'), findsNothing);
    expect(find.byType(Editor), findsOneWidget);

    final editor = tester.state<RichTextEditorState>(
      find.byType(RichTextEditor),
    );
    expect(editor.bodyTexts.join(' ').trim(), 'The house');
    expect(editor.find(wifi.substring(0, 8)), isEmpty);
    final markdown = MarkdownExporter.note([
      for (final b in editor.editorBlocks) b.node,
    ]);
    expect(markdown, contains(MarkdownExporter.secret));
    expect(markdown, isNot(contains(wifi)));

    await tester.pageBack();
    await settleUntil(tester, () => find.byType(Editor).evaluate().isEmpty);
    final row = (await _saved(tester)).single;
    expect(row['content'], wifi);
    await tester.runAsync(() async {
      expect(
        await BlockContentDatabase.instance.searchBlocks(wifi.substring(0, 8)),
        isEmpty,
      );
      final export = await ItemExport.workspace(db);
      expect(export.bytes, isNotEmpty);
    });
    await _end(tester);
  });

  testWidgets('made from the note; taken out, it stays in the vault', (
    tester,
  ) async {
    await _start(tester, guards: true);
    // A phone: it asks for its user, and nothing is typed.
    await _command(tester);
    await _tap(tester, _key('secret-new'));
    await _tap(tester, _key('vault-add-note'));
    await tester.enterText(find.byType(TextField).first, 'Alarm');
    await tester.enterText(find.byType(TextField).last, '1984');
    await _tap(tester, _key('vault-save'));
    expect(find.byType(SecretCard), findsOneWidget);
    expect(find.text('Alarm'), findsOneWidget);
    expect(vault.items, hasLength(2));

    await _tap(tester, _key('secret-remove'));
    expect(find.byType(SecretCard), findsNothing);
    expect(
      find.text('Taken out of the note. The secret stays in the vault.'),
      findsOneWidget,
    );
    expect(vault.items, hasLength(2));
    await tester.pageBack();
    await settle(tester);
    expect(await _saved(tester), isEmpty);
    await _end(tester);
  });

  testWidgets('given up, nothing is added; deleted in the vault, the card '
      'says so', (tester) async {
    await _start(tester, guards: true);
    store.recognised = false;
    await _command(tester);
    expect(find.byType(SecretCard), findsNothing);
    store.recognised = true;
    await _command(tester);
    await tester.pageBack();
    await settle(tester);
    expect(find.byType(SecretCard), findsNothing);
    await _command(tester);
    await _tap(tester, _key('secret-pick-$wifi'));
    expect(find.text('Wi-Fi'), findsOneWidget);
    await tester.runAsync(() => vault.delete(wifi));
    await settle(tester);
    expect(find.text('This secret is no longer in the vault'), findsOneWidget);
    expect(_key('secret-show'), findsNothing);
    await _end(tester);
  });
}
