import 'dart:io';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/property_search.dart';
import 'package:Cephal/services/note_versions.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/sync/net/sync_session.dart';
import 'package:Cephal/sync/net/wire.dart';
import 'package:Cephal/sync/sync_changes.dart';
import 'package:Cephal/sync/sync_model.dart';
import 'package:Cephal/sync/sync_recorder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

/// Devices of different versions (FR-12.9, sync design §7.7). The types
/// `hologram` (a value) and `sketch` (a text) stand for types of a newer
/// version: this version does not know them.
late Directory tmp;
late Replica a;
late Replica b;
late Replica c;

/// What [from] has that [to] lacks, through the wire format, as a session
/// sends it. [receiverKnows] false: [to] does not know the types of a newer
/// version, so it learns their kinds from the wire alone.
Future<void> _send(
  Replica from,
  Replica to, {
  bool receiverKnows = false,
}) async {
  final changes = await from.applier.changesFor(await to.applier.vector());
  final bytes = [
    for (final batch in Wire.batches(changes)) Wire.changes(batch),
  ];
  if (!receiverKnows) ContentKind.forgetLearned();
  for (final message in bytes) {
    await to.applier.apply(Wire.read(message)! as SyncChanges);
  }
}

Future<String?> _type(Replica r, String id) async =>
    (await r.db.query(
          'block',
          columns: ['type'],
          where: 'id = ?',
          whereArgs: [id],
        )).firstOrNull?['type']
        as String?;

Future<String?> _content(Replica r, String id) async =>
    (await r.db.query(
          'block_content',
          columns: ['content'],
          where: 'block_id = ?',
          whereArgs: [id],
        )).firstOrNull?['content']
        as String?;

Future<String?> _searchEntry(Replica r, String id) async =>
    (await r.db.rawQuery(
          'SELECT content FROM block_content_fts WHERE block_id = ?',
          [id],
        )).firstOrNull?['content']
        as String?;

/// A note made by a newer version: a title, a `hologram` (a value), a
/// `sketch` (a text with a tag and a link), a paragraph.
Future<void> _newerNote(Replica r) async {
  ContentKind.learn('hologram', ContentKind.value);
  ContentKind.learn('sketch', ContentKind.text);
  await r.note('n', 'Trip', ['Before']);
  await r.block(
    'holo',
    'hologram',
    '{"scene":"beach"}',
    parentId: 'n',
    order: 2,
  );
  await r.block(
    'sk',
    'sketch',
    'lines #drawing [[Trip]]',
    parentId: 'n',
    order: 3,
  );
  await r.block('after', 'paragraph', 'After', parentId: 'n', order: 4);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('cephal_sync_compat_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
    a = await Replica.open(tmp, 'a');
    b = await Replica.open(tmp, 'b');
    c = await Replica.open(tmp, 'c');
    for (final r in [a, b, c]) {
      await r.recorder.enable();
    }
  });

  tearDown(() async {
    ContentKind.forgetLearned();
    SyncModel.levelForTesting = null;
    for (final r in [a, b, c]) {
      await r.db.close();
    }
    BlockDatabase.useDatabaseForTesting(null);
    await tmp.delete(recursive: true);
  });

  group('the wire', () {
    test('hello carries the oldest format, the level and the level heard of, '
        'and protocol 6 still reads it and refuses it as 7', () {
      final bytes = Wire.hello(
        const Hello(
          protocol: 9,
          oldest: 7,
          replica: 'r1',
          vector: {'r1': 's1', 'r2': 's2'},
          level: 12,
          seen: ModelSeen(14, 1234),
        ),
      );
      final hello = Wire.read(bytes)! as Hello;
      expect(hello.protocol, 9);
      expect(hello.oldest, 7);
      expect(hello.replica, 'r1');
      expect(hello.vector, {'r1': 's1', 'r2': 's2'});
      expect(hello.level, 12);
      expect(hello.seen, const ModelSeen(14, 1234));

      // Read as protocol 6 read it: kind, protocol, replica, vector, end.
      final r = WireReader(bytes);
      expect(r.byte(), WireKind.hello.index);
      expect(r.uint(), 9);
      expect(r.string(), 'r1');
      expect(r.vector(), containsPair('r1', 's1'));
      expect(r.atEnd, isTrue);
    });

    test('a hello of protocol 6 reads as one with no level', () {
      final w =
          WireWriter()
            ..byte(WireKind.hello.index)
            ..uint(6)
            ..string('old')
            ..vector({'old': 's'});
      final hello = Wire.read(w.takeBytes())! as Hello;
      expect(hello.protocol, 6);
      expect(hello.oldest, 6);
      expect(hello.level, isNull);
      expect(hello.vector, {'old': 's'});
    });

    test('a field a later version adds to hello is ignored', () {
      final w =
          WireWriter()
            ..byte(WireKind.hello.index)
            ..uint(8)
            ..string('new')
            ..vector({'new': 's', '~oldest': '7', '~level': '9', '~else': 'x'});
      final hello = Wire.read(w.takeBytes())! as Hello;
      expect(hello.vector, {'new': 's'});
      expect(hello.oldest, 7);
      expect(hello.level, 9);
    });

    test('the format both speak is agreed on; none means a refusal', () {
      Hello peer(int protocol, int oldest) => Hello(
        protocol: protocol,
        oldest: oldest,
        replica: 'p',
        vector: const {},
      );
      expect(SyncSession.agreedProtocol(peer(7, 7)), 7);
      // A later version that still speaks this one's format.
      expect(SyncSession.agreedProtocol(peer(9, 7)), 7);
      // One that does not any more, and one from before protocol 7.
      expect(SyncSession.agreedProtocol(peer(9, 8)), isNull);
      expect(SyncSession.agreedProtocol(peer(6, 6)), isNull);
    });

    test('each block goes with its content kind', () async {
      await _newerNote(a);
      final changes = await a.applier.changesFor(const {});
      final read =
          Wire.read(Wire.changes(Wire.batches(changes).single))! as SyncChanges;
      final kinds = {for (final b in read.blocks) b.id: b.kind};
      expect(kinds['n'], ContentKind.none);
      expect(kinds['n-1'], ContentKind.text);
      expect(kinds['holo'], ContentKind.value);
      expect(kinds['sk'], ContentKind.text);
    });
  });

  group('a type of a newer version', () {
    test(
      'is kept as it came, with its kind, and passed on unchanged',
      () async {
        await _newerNote(a);
        await _send(a, b);

        expect(await _type(b, 'holo'), 'hologram');
        expect(await _type(b, 'sk'), 'sketch');
        expect(await _content(b, 'holo'), '{"scene":"beach"}');
        expect(await _content(b, 'sk'), 'lines #drawing [[Trip]]');
        // Learned from the wire, and kept for the next start.
        expect(ContentKind.learned('hologram'), ContentKind.value);
        ContentKind.forgetLearned();
        await SyncModel.loadKinds(b.db);
        expect(ContentKind.of('hologram'), ContentKind.value);
        expect(ContentKind.of('sketch'), ContentKind.text);

        // Not indexed: its text may not mean what it seems.
        expect(await _searchEntry(b, 'sk'), anyOf(isNull, ''));
        expect(await b.count('block_tags', "block_id = 'sk'"), 0);
        expect(await b.count('links', "source_block_id = 'sk'"), 0);

        // The app reads it as unknown, and writes its name back as it was.
        await b.run(() async {
          final blocks = await BlockDatabase.instance.getBlocksByNoteId('n');
          final holo = blocks.firstWhere((x) => x.id == 'holo');
          expect(holo.type, BlockType.unknown);
          expect(holo.rawType, 'hologram');
          holo.order = 5;
          await BlockDatabase.instance.updateBlock(holo);
        });
        expect(await _type(b, 'holo'), 'hologram');

        // A third device that never met the newer one gets it whole, through
        // this one.
        ContentKind.forgetLearned();
        await SyncModel.loadKinds(b.db);
        await _send(b, c, receiverKnows: true);
        expect(await _type(c, 'holo'), 'hologram');
        expect(await _content(c, 'holo'), '{"scene":"beach"}');
        expect(await _content(c, 'sk'), 'lines #drawing [[Trip]]');
        expect(
          (await c.db.query(
            'block',
            columns: ['order'],
            where: "id = 'holo'",
          )).single['order'],
          5.0,
        );
        expect(await c.recorder.mismatches(), isEmpty);
        expect(await b.recorder.mismatches(), isEmpty);
      },
    );

    test('goes through the trash and comes back with its name', () async {
      await _newerNote(a);
      await _send(a, b);
      await b.run(() async {
        final item = await TrashService.instance.moveToTrash('n');
        expect(await _type(b, 'holo'), isNull);
        await TrashService.instance.restore(item.id);
      });
      expect(await _type(b, 'holo'), 'hologram');
      expect(await _content(b, 'holo'), '{"scene":"beach"}');
      expect(await _searchEntry(b, 'sk'), anyOf(isNull, ''));
    });

    test('keeps its name in a version, and a restore writes it back', () async {
      await _newerNote(a);
      await _send(a, b);
      await b.run(() async {
        final db = await BlockDatabase.instance.database;
        await NoteVersions.instance.snapshotIfDue(db, 'n', force: true);
        await db.update('block', {'type': 'paragraph'}, where: "id = 'holo'");
        final versions = await NoteVersions.instance.list('n');
        final kept = await NoteVersions.instance.blocksOf(versions.first.id);
        final holo = kept.firstWhere((v) => v.id == 'holo');
        expect(holo.type, BlockType.unknown);
        expect(holo.typeName, 'hologram');
        await NoteVersions.instance.restore(versions.first.id);
      });
      expect(await _type(b, 'holo'), 'hologram');
    });

    test('an item of a newer version at home is listed, as unknown', () async {
      ContentKind.learn('canvas', ContentKind.value);
      await a.block('cv', 'canvas', 'board', order: 3);
      await _send(a, b);
      await b.run(() async {
        final items = await BlockDatabase.instance.listChildHomeBlocks(null);
        final canvas = items.singleWhere((x) => x.id == 'cv');
        expect(canvas.type, BlockType.unknown);
        expect(canvas.typeName, 'canvas');
      });
      // An unknown block inside a note is not a home item.
      await _newerNote(a);
      await _send(a, b);
      await b.run(() async {
        final all = await BlockDatabase.instance.listHomeBlocks();
        expect(all.map((x) => x.id), isNot(contains('holo')));
      });
    });
  });

  group('repairs', () {
    /// A paragraph nested under a PDF in a note: this version's rules
    /// move it out (I4), a newer one may allow it.
    Future<void> nestedUnderPdf(Replica r) async {
      await r.note('n', 'Photos', ['Intro']);
      await r.block(
        'pdf',
        'document',
        'attachments/x/a.pdf',
        parentId: 'n',
        order: 2,
      );
      await r.block('cap', 'paragraph', 'Caption', parentId: 'pdf', order: 0);
    }

    test('are left to a newer version heard of', () async {
      await nestedUnderPdf(a);
      await SyncModel.hear(
        b.db,
        ModelSeen(SyncModel.current + 1, DateTime.now().millisecondsSinceEpoch),
      );
      await _send(a, b, receiverKnows: true);
      expect(await b.parentOf('cap'), 'pdf');

      // A device that heard of none repairs.
      await _send(a, c, receiverKnows: true);
      expect(await c.parentOf('cap'), 'n');
    });

    test(
      'come back once the newer version was not heard of for 30 days',
      () async {
        await nestedUnderPdf(a);
        final old = DateTime.now().subtract(
          SyncModel.newerFor + const Duration(days: 1),
        );
        await SyncModel.hear(
          b.db,
          ModelSeen(SyncModel.current + 1, old.millisecondsSinceEpoch),
        );
        expect(await SyncModel.newerAround(b.db), isFalse);
        await _send(a, b, receiverKnows: true);
        expect(await b.parentOf('cap'), 'n');
      },
    );

    test(
      'the highest level heard of is kept, and the latest news of it',
      () async {
        const newer = SyncModel.current + 2;
        await SyncModel.hear(a.db, const ModelSeen(newer, 100));
        await SyncModel.hear(a.db, const ModelSeen(newer - 1, 500));
        expect(await SyncModel.seen(a.db), const ModelSeen(newer, 100));
        await SyncModel.hear(a.db, const ModelSeen(newer, 300));
        expect(await SyncModel.seen(a.db), const ModelSeen(newer, 300));
        // Its own level or lower is not news.
        await SyncModel.hear(b.db, ModelSeen(SyncModel.current, 1));
        expect((await SyncModel.seen(b.db)).level, SyncModel.current);
      },
    );
  });

  test('an update that knows more types indexes their blocks', () async {
    // The version before this one did not know paragraphs: a paragraph it
    // received was kept unindexed.
    await a.db.insert('sync_meta', {
      'key': 'known_types',
      'value': [
        for (final t in BlockType.knownNames)
          if (t != 'paragraph') t,
      ].join(','),
    });
    await a.note('n', 'Plan', []);
    await a.db.insert('block', {
      'id': 'p',
      'parent_id': 'n',
      'type': 'paragraph',
      'order': 1.0,
      'created_at': 1,
      'updated_at': 1,
    });
    await a.db.insert('block_content', {
      'id': 'cp',
      'block_id': 'p',
      'content': 'Read #book about [[Plan]]',
      'created_at': 1,
      'updated_at': 1,
    });
    expect(await _searchEntry(a, 'p'), isNull);

    expect(await a.run(() => a.applier.catchUpAfterUpdate()), 1);
    expect(await _searchEntry(a, 'p'), 'Read #book about [[Plan]]');
    expect(await a.count('block_tags', "block_id = 'p' AND tag = 'book'"), 1);
    expect(await a.count('links', "source_block_id = 'p'"), 1);
    // Once.
    expect(await a.run(() => a.applier.catchUpAfterUpdate()), 0);
  });

  test('a key starting with _ is internal', () async {
    expect(BlockPropertyDatabase.isInternal('_review'), isTrue);
    expect(BlockPropertyDatabase.isInternal('collapsed'), isTrue);
    expect(BlockPropertyDatabase.isInternal('status'), isFalse);
    await a.note('n', 'Plan', []);
    await a.run(() async {
      final db = await BlockDatabase.instance.database;
      await BlockPropertyDatabase.setValue(db, 'n', '_review', '{"due":1}');
      await BlockPropertyDatabase.setValue(db, 'n', 'status', 'draft');
      expect(await BlockPropertyDatabase.userValues(db, 'n'), {
        'status': 'draft',
      });
      expect(await PropertySearch.keys(), ['status']);
    });
  });

  test('a write of an unknown type without its name is refused', () {
    expect(
      () => typeNameOf(BlockType.unknown, null),
      throwsA(isA<StateError>()),
    );
    expect(BlockType.parse('nonsense'), BlockType.unknown);
    expect(BlockType.parse(null), BlockType.paragraph);
    expect(BlockType.parse('unknown'), BlockType.unknown);
    expect(BlockType.knownNames, isNot(contains('unknown')));
  });
}
