import 'dart:convert';

import 'package:Cephal/components/note_properties_sheet.dart';
import 'package:Cephal/components/pinned_section.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_aliases.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/export/markdown_files.dart';
import 'package:Cephal/services/export/workspace_snapshot.dart';
import 'package:Cephal/services/markdown_importer.dart';
import 'package:Cephal/services/pin_service.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/utils/markdown_parser.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

Future<void> _block(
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
  await db.rawInsert(
    'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
    [content ?? '', id],
  );
}

/// A note [id] titled [title], with a heading and these paragraphs.
Future<void> _note(
  String id,
  String title, [
  List<String> paragraphs = const [],
  String? parentId,
]) async {
  await _block(id, 'note', title, parentId: parentId);
  await _block('$id-t', 'heading1', title, parentId: id, order: 0);
  for (var i = 0; i < paragraphs.length; i++) {
    await _block(
      '$id-${i + 1}',
      'paragraph',
      paragraphs[i],
      parentId: id,
      order: i + 1.0,
    );
  }
}

Future<String?> _text(String id) async {
  final rows = await db.query(
    'block_content',
    where: 'block_id = ?',
    whereArgs: [id],
  );
  return rows.isEmpty ? null : rows.single['content'] as String?;
}

Future<List<String>> _linkTargets(String blockId) async => [
  for (final r in await db.query(
    'links',
    where: 'source_block_id = ?',
    whereArgs: [blockId],
  ))
    r['target_note_id'] as String,
];

Future<void> _open() async {
  db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: BlockDatabase.schemaVersion,
      onCreate: BlockDatabase.onCreate,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    ),
  );
  BlockDatabase.useDatabaseForTesting(db);
}

Future<void> _close() async {
  BlockDatabase.useDatabaseForTesting(null);
  await db.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('pinned items (FR-4.10)', () {
    setUp(_open);
    tearDown(_close);

    test('are listed in the order they were pinned, then reordered', () async {
      await _note('a', 'Alpha');
      await _block('f', 'folder', 'Projects');
      await _note('b', 'Beta');

      await PinService.instance.pin('b');
      await PinService.instance.pin('f');
      await PinService.instance.pin('a');
      expect(
        [for (final p in await PinService.instance.list()) p.id],
        ['b', 'f', 'a'],
      );
      expect((await PinService.instance.list())[1].isFolder, isTrue);

      await PinService.instance.reorder(['a', 'b', 'f']);
      expect(
        [for (final p in await PinService.instance.list()) p.id],
        ['a', 'b', 'f'],
      );

      await PinService.instance.unpin('b');
      expect(await PinService.instance.isPinned('b'), isFalse);
      expect(
        [for (final p in await PinService.instance.list()) p.id],
        ['a', 'f'],
      );
    });

    test('leave with the trash and come back when restored', () async {
      await _note('a', 'Alpha', ['text']);
      await PinService.instance.pin('a');

      final item = await TrashService.instance.moveToTrash('a');
      expect(await PinService.instance.list(), isEmpty);

      await TrashService.instance.restore(item.id);
      expect([for (final p in await PinService.instance.list()) p.id], ['a']);
    });

    testWidgets('the section opens, unpins and shows the titles', (
      tester,
    ) async {
      PinnedItem? opened;
      PinnedItem? unpinned;
      const items = [
        PinnedItem(
          id: 'a',
          type: BlockType.note,
          title: 'Alpha',
          parentId: null,
          order: 0,
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PinnedSection(
              items: items,
              onOpen: (i) => opened = i,
              onUnpin: (i) => unpinned = i,
              onReorder: (_, __) {},
            ),
          ),
        ),
      );
      await tester.tap(find.text('Alpha'));
      expect(opened?.id, 'a');
      await tester.tap(find.byTooltip('Unpin'));
      expect(unpinned?.id, 'a');
    });
  });

  group('daily note (FR-4.11)', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await _open();
    });
    tearDown(_close);

    final day = DateTime(2026, 11, 24, 8, 30);

    test('is made once a day in the Journal folder', () async {
      final id = await DailyNoteService.instance.today(now: day);
      expect(await _text(id), '2026-11-24');

      final note = await BlockDatabase.instance.getBlockById(id);
      final journal = await BlockDatabase.instance.getBlockById(
        note!.parentId!,
      );
      expect(await _text(journal!.id), 'Journal');

      // Title and an empty paragraph to type in.
      final children = await BlockDatabase.instance.getBlocksByNoteId(id);
      expect(children.map((c) => c.type.name), ['heading1', 'paragraph']);

      // Later the same day, even renamed: the same note.
      await db.update(
        'block_content',
        {'content': 'Busy day'},
        where: 'block_id = ?',
        whereArgs: [id],
      );
      expect(
        await DailyNoteService.instance.today(
          now: day.add(const Duration(hours: 10)),
        ),
        id,
      );

      // The next day: a new note, in the same Journal.
      final next = await DailyNoteService.instance.today(
        now: day.add(const Duration(days: 1)),
      );
      expect(next, isNot(id));
      expect(
        (await BlockDatabase.instance.getBlockById(next))!.parentId,
        journal.id,
      );
    });

    test('follows the title format, and never takes a used title', () async {
      await _note('x', '24/11/2026');
      await DailyNoteService.instance.setFormat(DailyTitleFormat.dayMonthYear);
      final id = await DailyNoteService.instance.today(now: day);
      expect(await _text(id), '24/11/2026 (2)');
      expect(DailyTitleFormat.long.title(day, 'en'), contains('2026'));
    });
  });

  group('aliases (FR-6.8)', () {
    setUp(_open);
    tearDown(_close);

    test('resolve as links, and are unique with the titles', () async {
      await _note('n', 'Machine learning');
      await _note('o', 'Other');

      expect(await NoteAliases.add('n', ' ML '), isNull);
      expect(await NoteAliases.of(db, 'n'), ['ML']);
      expect(await NoteTitles.findNoteByTitle(db, 'ml'), 'n');
      expect(await LinkDatabase.instance.getNoteIdByTitle('ML'), 'n');
      expect(await LinkDatabase.instance.getNoteIdsByTitles(['ml', 'Other']), {
        'ml': 'n',
        'Other': 'o',
      });

      expect(await NoteAliases.add('o', 'ml'), AliasProblem.taken);
      expect(
        await NoteAliases.add('o', 'machine LEARNING'),
        AliasProblem.taken,
      );
      expect(
        await NoteAliases.add('n', 'Machine learning'),
        AliasProblem.alreadyThisNote,
      );
      expect(await NoteAliases.add('n', 'ML'), AliasProblem.alreadyThisNote);
      expect(await NoteAliases.add('n', '  '), AliasProblem.empty);
      expect(await NoteAliases.add('n', 'a]b'), AliasProblem.invalid);

      // A new note cannot take an alias as its title either.
      expect(await NoteTitles.uniqueTitle(db, 'ML'), 'ML (2)');
    });

    test('a link written before the alias resolves once it exists, and stops '
        'when it is removed', () async {
      await _note('n', 'Machine learning');
      await _note('s', 'Source', ['read about [[ML]] today']);

      await NoteAliases.add('n', 'ML');
      expect(await _linkTargets('s-1'), ['n']);
      expect(
        (await LinkDatabase.instance.getBacklinks(
          'n',
        )).map((b) => b.sourceBlockId),
        ['s-1'],
      );

      await NoteAliases.remove('n', 'ML');
      expect(await NoteAliases.of(db, 'n'), isEmpty);
      expect(await _linkTargets('s-1'), isEmpty);
      expect(await _text('s-1'), 'read about [[ML]] today');
    });

    test('renaming an alias rewrites the links written with it', () async {
      await _note('n', 'Machine learning');
      await _note('s', 'Source', ['see [[ML]] and [[Machine learning]]']);
      await NoteAliases.add('n', 'ML');

      expect(await NoteAliases.rename('n', 'ML', 'M.L.'), isNull);
      expect(await NoteAliases.of(db, 'n'), ['M.L.']);
      expect(await _text('s-1'), 'see [[M.L.]] and [[Machine learning]]');
      expect(
        await NoteAliases.rename('n', 'M.L.', 'Machine learning'),
        AliasProblem.alreadyThisNote,
      );
    });

    test('are mentions, and are linked as written', () async {
      await _note('n', 'Machine learning');
      await _note('s', 'Source', ['ML is fun']);
      await NoteAliases.add('n', 'ML');

      final mentions = await LinkDatabase.instance.getMentions(
        'n',
        'Machine learning',
      );
      expect(mentions.map((m) => m.sourceBlockId), ['s-1']);

      await LinkDatabase.instance.linkMention(
        's-1',
        'Machine learning',
        noteId: 'n',
      );
      expect(await _text('s-1'), '[[ML]] is fun');
      expect(await _linkTargets('s-1'), ['n']);
    });

    test('are offered in the [[ autocomplete with their note', () async {
      await _note('n', 'Machine learning');
      await NoteAliases.add('n', 'ML');
      final suggestions = await BlockContentDatabase.instance
          .searchNotesForLink('ml');
      expect(suggestions.first.noteTitle, 'ML');
      expect(suggestions.first.aliasOf, 'Machine learning');
      expect(suggestions.first.noteId, 'n');
    });

    test('are written in the front matter and read back on import', () async {
      await _note('n', 'Machine learning', ['text']);
      await NoteAliases.add('n', 'ML');
      final snapshot = await WorkspaceSnapshot.read(db);
      final markdown = MarkdownFiles.note(snapshot, snapshot.byId['n']!);
      expect(markdown, contains('aliases: ["ML"]'));

      expect(MarkdownParser.parse(markdown).aliases, ['ML']);

      await TrashService.instance.moveToTrash('n');
      final id = await MarkdownImporter().importText(
        '---\ntitle: Deep learning\naliases: [DL, "Deep nets", DL]\n---\nbody',
      );
      expect(await NoteAliases.of(db, id), ['DL', 'Deep nets']);
      expect(
        jsonDecode(
          (await BlockPropertyDatabase.getValue(
            db,
            id,
            BlockPropertyDatabase.keyAliases,
          ))!,
        ),
        ['DL', 'Deep nets'],
      );
    });
  });

  group('the property panel (FR-2.9)', () {
    setUp(_open);
    tearDown(_close);

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('adds an alias, refuses a taken one, adds a property', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await _note('n', 'Machine learning');
        await _note('o', 'Other');
      });
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: NotePropertiesSheet(noteId: 'n')),
        ),
      );
      await settle(tester);

      await tester.enterText(find.byKey(const ValueKey('alias-new')), 'ML');
      await tester.tap(find.byKey(const ValueKey('alias-add')));
      await settle(tester);
      expect(find.byKey(const ValueKey('alias-ML')), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('alias-new')), 'other');
      await tester.tap(find.byKey(const ValueKey('alias-add')));
      await settle(tester);
      expect(
        find.text('Another note already has this title or alias.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('property-add')));
      await settle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('property-key')),
        'type',
      );
      await tester.enterText(
        find.byKey(const ValueKey('property-value')),
        'permanent',
      );
      await tester.tap(find.byKey(const ValueKey('property-save')));
      await settle(tester);
      expect(find.byKey(const ValueKey('property-type')), findsOneWidget);

      await tester.runAsync(() async {
        expect(await BlockPropertyDatabase.userValues(db, 'n'), {
          'type': 'permanent',
        });
        expect(await NoteAliases.of(db, 'n'), ['ML']);
      });
    });
  });
}
