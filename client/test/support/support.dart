import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/search_index.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/services/media_indexer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// What the tests share: a database, blocks in it, and waiting for the app.

/// An empty Cephal database in memory.
///
/// Its queries run in the test's own isolate: they are over as soon as the
/// code that waits for them runs, where a second isolate made each test wait
/// for messages in real time.
Future<Database> openTestDatabase() {
  // What an earlier test was still reading would hold this one's files.
  MediaIndexer.resetQueue();
  return databaseFactoryFfiNoIsolate.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: BlockDatabase.schemaVersion,
      onCreate: BlockDatabase.onCreate,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    ),
  );
}

/// Writes a block, its text and its search entry in [db].
Future<void> insertBlock(
  DatabaseExecutor db,
  String id,
  String type,
  String? content, {
  String? parentId,
  double order = 1,
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parentId,
    'type': type,
    'order': order,
    'created_at': 1,
    'updated_at': 1,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': 1,
    'updated_at': 1,
  });
  await SearchIndex.set(db, id, content ?? '');
}

/// Adds a new block through the app's services, and returns its id.
Future<String> addBlock(BlockType type, String title, String? parent) async {
  final block = BlockFactory.create(type: type, parent: parent);
  await BlockDatabase.instance.insertBlock(block);
  await BlockContentDatabase.instance.insertBlockContent(
    BlockContentFactory.create(content: title, blockId: block.id),
    block,
  );
  return block.id;
}

/// A block as the editor holds it, not in the database.
BlockNode blockNode(
  String id,
  BlockType type,
  String text,
  double order, {
  String? parentId,
}) {
  final now = DateTime.now();
  return BlockNode(
    id: id,
    parentId: parentId,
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

/// Lets the app work and draw: each round gives real time to what needs it
/// (files, other isolates) and moves the clock of the test by [step].
///
/// To wait for something that takes long, use [settleUntil]: a machine under
/// load may need more rounds.
Future<void> settle(
  WidgetTester tester, {
  int rounds = 12,
  Duration step = const Duration(milliseconds: 50),
}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(step);
  }
}

/// [settle]s until [done] holds, for at most [maxRounds].
Future<void> settleUntil(
  WidgetTester tester,
  bool Function() done, {
  int maxRounds = 1000,
}) async {
  for (var i = 0; i < maxRounds && !done(); i++) {
    await settle(tester, rounds: 1);
  }
}

/// Takes the app off the screen and lets it finish what it was doing.
Future<void> closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await settle(tester, rounds: 8);
}
