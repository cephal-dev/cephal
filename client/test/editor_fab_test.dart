import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

BlockNode _node(String id, BlockType type, String text, double order) {
  final now = DateTime.now();
  return BlockNode(
    id: id,
    parentId: type == BlockType.note ? null : 'n',
    type: type,
    order: order,
    blockContent: BlockContent(
      id: 'c-$id',
      blockId: id,
      content: text,
      createdAt: now,
      updatedAt: now,
    ),
    children: type == BlockType.note ? [] : null,
    createdAt: now,
    updatedAt: now,
  );
}

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The voice button of a note stays while the keyboard is up, above the
/// backlinks, whose chevron sits just above the keyboard (#152, #184).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  testWidgets('the voice button stays above the backlinks while the '
      'keyboard is up', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final node = _node('n', BlockType.note, 'Plan', 0);
    node.children!
      ..add(_node('n-t', BlockType.heading1, 'Plan', 0))
      ..add(_node('n-1', BlockType.paragraph, 'a line', 1));
    // Another note links here: the backlinks panel shows.
    await tester.runAsync(() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final (id, parent, type, text) in [
        ('n', null, 'note', 'Plan'),
        ('n-t', 'n', 'heading1', 'Plan'),
        ('n-1', 'n', 'paragraph', 'a line'),
        ('m', null, 'note', 'Other'),
        ('m-t', 'm', 'heading1', 'Other'),
        ('m-1', 'm', 'paragraph', 'see [[Plan]]'),
      ]) {
        await db.insert('block', {
          'id': id,
          'parent_id': parent,
          'type': type,
          'order': 0,
          'created_at': now,
          'updated_at': now,
        });
        await db.insert('block_content', {
          'id': 'c-$id',
          'block_id': id,
          'content': text,
          'created_at': now,
          'updated_at': now,
        });
      }
      await db.insert('links', {
        'id': 'l',
        'source_block_id': 'm-1',
        'target_note_id': 'n',
        'created_at': now,
      });
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: node),
      ),
    );
    await _settle(tester);
    final voice = find.byKey(const ValueKey('editor-voice'));
    final backlinks = find.byType(ExpansionTile);
    expect(voice, findsOneWidget);
    expect(backlinks, findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await _settle(tester);
    expect(voice, findsOneWidget);
    // Above the panel, clear of its row and chevron, and above the keyboard.
    final panelTop = tester.getTopLeft(backlinks).dy;
    expect(tester.getRect(voice).bottom, lessThanOrEqualTo(panelTop));
    expect(tester.getRect(voice).bottom, lessThan(844 - 300));

    tester.view.viewInsets = FakeViewPadding.zero;
    await _settle(tester);
    expect(voice, findsOneWidget);
  });

  testWidgets('the voice button stays clear of the mentions\' Link button '
      '(#224)', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final node = _node('n', BlockType.note, 'Plan', 0);
    node.children!
      ..add(_node('n-t', BlockType.heading1, 'Plan', 0))
      ..add(_node('n-1', BlockType.paragraph, 'a line', 1));
    // Another note mentions this one without a link.
    await tester.runAsync(() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final (id, parent, type, text, order) in [
        ('n', null, 'note', 'Plan', 0),
        ('n-t', 'n', 'heading1', 'Plan', 0),
        ('n-1', 'n', 'paragraph', 'a line', 1),
        ('m', null, 'note', 'Other', 1),
        ('m-t', 'm', 'heading1', 'Other', 0),
        ('m-1', 'm', 'listItem', 'Plan', 1),
      ]) {
        await db.insert('block', {
          'id': id,
          'parent_id': parent,
          'type': type,
          'order': order,
          'created_at': now,
          'updated_at': now,
        });
        await db.insert('block_content', {
          'id': 'c-$id',
          'block_id': id,
          'content': text,
          'created_at': now,
          'updated_at': now,
        });
      }
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: node),
      ),
    );
    await _settle(tester);
    final voice = find.byKey(const ValueKey('editor-voice'));
    final mentions = find.byType(ExpansionTile).first;
    await tester.tap(mentions);
    await _settle(tester, rounds: 20);
    final link = find.widgetWithText(TextButton, 'Link');
    expect(link, findsOneWidget);
    // Keyboard down: the button floats above the open panel, not over it.
    expect(
      tester.getRect(voice).overlaps(tester.getRect(link)),
      isFalse,
    );
    expect(
      tester.getRect(voice).bottom,
      lessThanOrEqualTo(tester.getTopLeft(mentions).dy),
    );
  });
}
