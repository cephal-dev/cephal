import 'package:Cephal/components/template_picker.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/task_reminders.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:Cephal/services/template_service.dart';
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

/// The Templates folder with a note [id] titled [title] holding [blocks].
Future<String> _template(
  String id,
  String title,
  List<(String, String)> blocks,
) async {
  final folder = await TemplateService.instance.ensureFolder();
  await _block(id, 'note', title, parentId: folder);
  await _block('$id-t', 'heading1', title, parentId: id, order: 0);
  for (var i = 0; i < blocks.length; i++) {
    final (type, text) = blocks[i];
    await _block('$id-${i + 1}', type, text, parentId: id, order: i + 1.0);
  }
  return folder;
}

Future<List<(String, String?)>> _children(String noteId) async => [
  for (final b in await BlockDatabase.instance.getBlocksByNoteId(noteId))
    (b.type.name, await _text(b.id)),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  final now = DateTime(2026, 11, 24, 9, 5);

  group('templates (FR-6.7)', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await _open();
      await TemplateService.instance.setDailyTemplate(null);
    });
    tearDown(_close);

    test('fill replaces the placeholders', () {
      expect(
        TemplateService.fill(
          'On {{date}} at {{ TIME }}: {{title}} {{other}}',
          now: now,
          title: 'Kick-off',
        ),
        'On 2026-11-24 at 09:05: Kick-off {{other}}',
      );
    });

    test('the folder is made once and found by its property', () async {
      final a = await TemplateService.instance.ensureFolder();
      await db.update(
        'block_content',
        {'content': 'Mes modèles'},
        where: 'block_id = ?',
        whereArgs: [a],
      );
      expect(await TemplateService.instance.ensureFolder(), a);
      expect(await TemplateService.instance.folderId(), a);
      expect(await TemplateService.instance.list(), isEmpty);
    });

    test('lists the notes of the folder and its sub-folders', () async {
      final folder = await _template('t1', 'Meeting', []);
      await _block('sub', 'folder', 'Work', parentId: folder);
      await _note('t2', 'Book', [], 'sub');
      await _note('x', 'Not a template');
      expect(
        [for (final t in await TemplateService.instance.list()) t.title],
        ['Book', 'Meeting'],
      );
    });

    test('a new note copies the blocks, properties and indexes', () async {
      await _note('target', 'Target');
      await _template('t', 'Meeting {{date}}', [
        ('heading2', 'Attendees'),
        ('listItem', 'Notes of {{title}} #meeting'),
        ('todoItem', 'Send the minutes'),
        ('paragraph', 'See [[Target]]'),
        ('code', 'echo {{date}}'),
      ]);
      await BlockPropertyDatabase.setValue(db, 't', 'type', 'meeting');
      await BlockPropertyDatabase.setValue(db, 't', 'day', '{{date}}');
      await BlockPropertyDatabase.setValue(
        db,
        't',
        BlockPropertyDatabase.keyPinned,
        '0',
      );
      await _block('dest', 'folder', 'Work');

      final id = await TemplateService.instance.createNote(
        't',
        parentId: 'dest',
        now: now,
      );
      final note = await BlockDatabase.instance.getBlockById(id);
      expect(note!.parentId, 'dest');
      expect(await _text(id), 'Meeting 2026-11-24');
      final children = await _children(id);
      expect(children, [
        ('heading1', 'Meeting 2026-11-24'),
        ('heading2', 'Attendees'),
        ('listItem', 'Notes of Meeting 2026-11-24 #meeting'),
        ('todoItem', 'Send the minutes'),
        ('paragraph', 'See [[Target]]'),
        ('code', 'echo {{date}}'),
      ]);
      // New ids, the template is untouched.
      final ids = [
        for (final b in await BlockDatabase.instance.getBlocksByNoteId(id))
          b.id,
      ];
      expect(ids.where((i) => i.startsWith('t-')), isEmpty);
      expect((await _children('t')).length, 6);

      // Only the user's properties, filled in.
      expect(await BlockPropertyDatabase.userValues(db, id), {
        'day': '2026-11-24',
        'type': 'meeting',
      });
      expect(
        await BlockPropertyDatabase.getValue(
          db,
          id,
          BlockPropertyDatabase.keyPinned,
        ),
        isNull,
      );

      final tagged = await db.query(
        'block_tags',
        where: 'tag = ?',
        whereArgs: ['meeting'],
      );
      expect(tagged.map((r) => r['block_id']), contains(isNot('t-2')));
      expect(tagged.length, 1);
      final linkRows = await db.query(
        'links',
        where: 'target_note_id = ?',
        whereArgs: ['target'],
      );
      expect(linkRows.length, 1);

      // A second note from it gets another title.
      final again = await TemplateService.instance.createNote('t', now: now);
      expect(await _text(again), 'Meeting 2026-11-24 (2)');
      expect(
        (await BlockDatabase.instance.getBlockById(again))!.parentId,
        isNull,
      );
    });

    test('an empty template gives one empty paragraph', () async {
      await _template('t', 'Blank', []);
      final id = await TemplateService.instance.createNote('t', now: now);
      expect(await _children(id), [
        ('heading1', 'Blank (2)'),
        ('paragraph', ''),
      ]);
    });

    test('the daily note is made from the chosen template', () async {
      await _template('t', 'Daily', [
        ('heading2', 'Log of {{title}}'),
        ('todoItem', 'Review the inbox'),
      ]);
      await BlockPropertyDatabase.setValue(db, 't', 'type', 'journal');
      await TemplateService.instance.setDailyTemplate('t');
      expect(await TemplateService.instance.dailyTemplate(), 't');

      final id = await DailyNoteService.instance.today(now: now);
      expect(await _children(id), [
        ('heading1', '2026-11-24'),
        ('heading2', 'Log of 2026-11-24'),
        ('todoItem', 'Review the inbox'),
      ]);
      expect(await BlockPropertyDatabase.userValues(db, id), {
        'type': 'journal',
      });

      // A deleted template counts as none.
      await db.delete('block', where: 'id = ?', whereArgs: ['t']);
      expect(await TemplateService.instance.dailyTemplate(), isNull);
      final next = await DailyNoteService.instance.today(
        now: now.add(const Duration(days: 1)),
      );
      expect((await _children(next)).map((c) => c.$1), [
        'heading1',
        'paragraph',
      ]);
    });

    test('the to-do items of templates are no tasks', () async {
      await _template('t', 'Weekly', [
        ('todoItem', 'Plan the week @2026-12-01'),
      ]);
      await _note('n', 'Real');
      await _block(
        'n-todo',
        'todoItem',
        'Buy milk @2026-12-01',
        parentId: 'n',
        order: 1,
      );
      final groups = await TaskService.instance.load();
      expect(groups.map((g) => g.noteId), ['n']);

      final reminders =
          await TaskReminders(
            backend: _QuietBackend(),
            locale: () => const Locale('en'),
            clock: () => now,
          ).plan();
      expect(reminders.map((r) => r.blockId), ['n-todo']);
    });
  });

  group('template picker', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await _open();
    });
    tearDown(_close);

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<TemplateChoice?> Function() host(WidgetTester tester) {
      TemplateChoice? result;
      var done = false;
      return () async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder:
                  (context) => Scaffold(
                    body: TextButton(
                      onPressed: () async {
                        result = await TemplatePicker.pick(context);
                        done = true;
                      },
                      child: const Text('open'),
                    ),
                  ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await settle(tester);
        return done ? result : null;
      };
    }

    testWidgets('lists the templates and returns the one tapped', (
      tester,
    ) async {
      await tester.runAsync(() => _template('t', 'Meeting', []));
      await host(tester)();
      expect(find.text('Meeting'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('template-t')));
      await settle(tester);
      expect(find.text('Meeting'), findsNothing);
    });

    testWidgets('with no template, explains and offers the folder', (
      tester,
    ) async {
      await host(tester)();
      expect(
        find.textContaining('A template is a note of the Templates folder'),
        findsOneWidget,
      );
      expect(find.textContaining('{{date}}'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('open-templates-folder')),
        findsOneWidget,
      );
    });
  });
}

class _QuietBackend implements ReminderBackend {
  @override
  Future<void> init(void Function(String noteId) onTap) async {}
  @override
  Future<String?> launchNoteId() async => null;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> replaceAll(List<Reminder> reminders) async {}
}
