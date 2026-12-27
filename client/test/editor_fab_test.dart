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

import 'support/support.dart';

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

/// The buttons of a note that add a photo or a dictation stay right above the
/// keyboard, and never over the backlinks (#152, #184, #224), which are under
/// them and hide while the keyboard is up.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  testWidgets('the voice button stays right above the keyboard, clear of the '
      'backlinks', (tester) async {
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
    await settle(tester);
    final voice = find.byKey(const ValueKey('editor-voice'));
    final backlinks = find.byType(ExpansionTile);
    expect(voice, findsOneWidget);
    expect(backlinks, findsOneWidget);

    // The panels are under the buttons, at the very bottom.
    expect(
      tester.getRect(backlinks).top,
      greaterThanOrEqualTo(tester.getRect(voice).bottom),
    );
    expect(tester.getRect(backlinks).bottom, 844);
    await tester.tap(backlinks);
    await settle(tester, rounds: 20);
    expect(find.text('see [[Plan]]'), findsOneWidget);

    // Not between the buttons and the keyboard.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await settle(tester);
    expect(voice, findsOneWidget);
    expect(backlinks, findsNothing);
    expect(tester.getRect(voice).bottom, inInclusiveRange(530, 544));

    // Back as they were once it is down.
    tester.view.viewInsets = FakeViewPadding.zero;
    await settle(tester);
    expect(voice, findsOneWidget);
    expect(find.text('see [[Plan]]'), findsOneWidget);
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
    await settle(tester);
    final voice = find.byKey(const ValueKey('editor-voice'));
    final mentions = find.byType(ExpansionTile).first;
    await tester.tap(mentions);
    await settle(tester, rounds: 20);
    final link = find.widgetWithText(TextButton, 'Link');
    expect(link, findsOneWidget);
    expect(tester.getRect(voice).overlaps(tester.getRect(link)), isFalse);
  });
}
