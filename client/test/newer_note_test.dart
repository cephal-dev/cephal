import 'package:Cephal/components/block_node_tile.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A note or an item made by a newer version of Cephal, on this one
/// (FR-12.9, sync design §7.7): read-only, kept as it is, explained.
late Database db;

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _row(
  String id,
  String? parent,
  String type,
  String text,
  double order,
) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parent,
    'type': type,
    'order': order,
    'created_at': 1,
    'updated_at': 1,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': text,
    'created_at': 1,
    'updated_at': 1,
  });
}

/// The note [id] as the app loads it before opening it.
Future<BlockNode> _load(String id) async {
  final block = (await BlockDatabase.instance.getBlockById(id))!;
  final node = BlockNode.fromBlockAndContent(
    block,
    await BlockContentDatabase.instance.selectBlockContent(id),
  );
  final children = await BlockDatabase.instance.getBlocksByNoteId(id);
  final contents = {
    for (final c in await BlockContentDatabase.instance.selectListBlockContent(
      children,
    ))
      c.blockId: c,
  };
  node.children = [
    for (final b in children) BlockNode.fromBlockAndContent(b, contents[b.id]!),
  ];
  return node;
}

Future<void> _open(WidgetTester tester, BlockNode node) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder:
            (context) => Scaffold(
              body: TextButton(
                onPressed:
                    () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => Editor(node: node),
                      ),
                    ),
                child: const Text('open'),
              ),
            ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
    await _row('n', null, 'note', 'Trip', 1);
    await _row('t', 'n', 'heading1', 'Trip', 0);
    await _row('p', 'n', 'paragraph', 'Before the beach', 1);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  testWidgets('a note holding a block of a newer version opens read-only, '
      'says why, and the way back writes nothing', (tester) async {
    await tester.runAsync(
      () => _row('holo', 'n', 'hologram', '{"scene":"beach"}', 2),
    );
    final node = (await tester.runAsync(() => _load('n')))!;
    expect(node.children!.last.type, BlockType.unknown);
    await _open(tester, node);

    expect(find.byKey(const ValueKey('newer-note-banner')), findsOneWidget);
    expect(find.text('Made with a newer version of Cephal'), findsOneWidget);
    expect(find.byKey(const ValueKey('newer-holo')), findsOneWidget);
    expect(find.text('Before the beach'), findsOneWidget);
    expect(find.byType(RichTextEditor), findsNothing);
    expect(find.byType(TextField), findsNothing);

    Future<List<Map<String, Object?>>> rows() => db.rawQuery(
      'SELECT b.id, b.type, b."order", b.updated_at, c.content FROM block b '
      'JOIN block_content c ON c.block_id = b.id ORDER BY b.id',
    );
    final before = await tester.runAsync(rows);
    await tester.pageBack();
    await _settle(tester);
    expect(find.text('open'), findsOneWidget);
    expect(await tester.runAsync(rows), before);
  });

  testWidgets('a block of a newer version arriving in an open note: what '
      'was typed is saved, then the note turns read-only', (tester) async {
    final node = (await tester.runAsync(() => _load('n')))!;
    await _open(tester, node);
    expect(find.byType(RichTextEditor), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Before the beach'),
      'Before the beach, at dawn',
    );
    await tester.pump();

    // Another device sends a block of a type this version does not know.
    await tester.runAsync(
      () => _row('holo', 'n', 'hologram', '{"scene":"beach"}', 2),
    );
    SyncEvents.emit(const RemoteChanges(changed: {'n'}));
    // The save of what was typed, then the note read again.
    await _settle(tester, rounds: 40);

    expect(find.byKey(const ValueKey('newer-note-banner')), findsOneWidget);
    expect(find.text('Before the beach, at dawn'), findsOneWidget);
    final saved = await tester.runAsync(
      () => db.query('block_content', where: "block_id = 'p'"),
    );
    expect(saved!.single['content'], 'Before the beach, at dawn');
    final holo = await tester.runAsync(
      () => db.query('block', where: "id = 'holo'"),
    );
    expect(holo!.single['type'], 'hologram');
  });

  testWidgets('an item of a newer version on the home screen says to '
      'update', (tester) async {
    final now = DateTime.now();
    final item = BlockNode(
      id: 'cv',
      parentId: null,
      type: BlockType.unknown,
      rawType: 'canvas',
      order: 1,
      blockContent: BlockContent(
        id: 'c-cv',
        blockId: 'cv',
        content: 'board',
        createdAt: now,
        updatedAt: now,
      ),
      children: null,
      createdAt: now,
      updatedAt: now,
    );
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => HomeStateManager(),
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BlockNodeTile(
              node: item,
              onDelete: (_) async {},
              onTap: (_, _, {node}) async {},
              order: 0,
              isGridView: false,
              onDroppedOntoFolder: (_, _) async {},
              onDroppedToRoot: (_) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Item from a newer version of Cephal'), findsOneWidget);
    await tester.tap(find.text('Item from a newer version of Cephal'));
    await tester.pump();
    expect(
      find.text('Update Cephal on this device to open it'),
      findsNWidgets(2),
    );
  });
}
