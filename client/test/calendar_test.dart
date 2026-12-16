import 'package:Cephal/components/calendar_page.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/calendar_service.dart';
import 'package:Cephal/services/calendar_settings.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

/// Friday 2026-12-04 at noon: the "now" of every test.
final now = DateTime(2026, 12, 4, 12);

int _at(int month, int day, {int year = 2026}) =>
    DateTime(year, month, day, 10).millisecondsSinceEpoch;

Future<void> _row(
  String id,
  String type,
  String content, {
  String? parentId,
  double order = 1,
  int? at,
}) async {
  final time = at ?? _at(10, 1);
  await db.insert('block', {
    'id': id,
    'parent_id': parentId,
    'type': type,
    'order': order,
    'created_at': time,
    'updated_at': time,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': time,
    'updated_at': time,
  });
  await db.rawInsert(
    'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
    [content, id],
  );
}

/// A note made at [at] with its title and (type, text) blocks `id-1`...
Future<void> _note(
  String id,
  String title,
  List<(String, String)> blocks, {
  int? at,
  String? folder,
}) async {
  await _row(id, 'note', title, parentId: folder, at: at);
  await _row('$id-t', 'heading1', title, parentId: id, order: 0, at: at);
  for (var i = 0; i < blocks.length; i++) {
    await _row(
      '$id-${i + 1}',
      blocks[i].$1,
      blocks[i].$2,
      parentId: id,
      order: i + 1.0,
      at: at,
    );
  }
}

/// Changes the text of [blockId] at [at], as a save would.
Future<void> _edit(String blockId, int at) async {
  await db.update(
    'block',
    {'updated_at': at},
    where: 'id = ?',
    whereArgs: [blockId],
  );
  await db.update(
    'block_content',
    {'updated_at': at},
    where: 'block_id = ?',
    whereArgs: [blockId],
  );
}

Future<void> _openDb() async {
  SharedPreferences.setMockInitialValues({});
  CalendarSettings.instance.reset();
  db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: BlockDatabase.schemaVersion,
      onCreate: BlockDatabase.onCreate,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    ),
  );
  BlockDatabase.useDatabaseForTesting(db);
  DailyNoteService.instance.clearDrafts();
}

Future<void> _closeDb() async {
  BlockDatabase.useDatabaseForTesting(null);
  await db.close();
}

/// A month of the workspace: a daily note on the 2nd, tasks on the 1st
/// (overdue), the 4th and the 10th, a note dated the 24th, notes created on
/// the 3rd and changed on the 4th.
Future<void> _december() async {
  await _note('d2', '2026-12-02', [('paragraph', 'wrote')], at: _at(12, 2));
  await BlockPropertyDatabase.setValue(db, 'd2', 'daily', '2026-12-02');
  await _note('w', 'Work', [
    ('todoItem', 'late @2026-12-01'),
    ('todoItem', 'call @2026-12-04 16:00'),
    ('todoDone', 'sent @2026-12-04'),
    ('todoItem', 'plan @2026-12-10'),
    ('todoItem', 'no date'),
  ]);
  await _note('party', 'Party', []);
  await BlockPropertyDatabase.setValue(db, 'party', 'date', '2026-12-24 19:00');
  await _note('fresh', 'Fresh', [('paragraph', 'x')], at: _at(12, 3));
  await _edit('w-5', _at(12, 4));
  // A template is never shown.
  await _row('tpl', 'folder', 'Templates');
  await BlockPropertyDatabase.setValue(db, 'tpl', 'system', 'templates');
  await _note('t', 'Meeting', [
    ('todoItem', 'agenda @2026-12-04'),
  ], folder: 'tpl');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('the grid', () {
    test('whole weeks from the locale first day', () {
      // December 2026 starts on a Tuesday and ends on a Thursday.
      final monday = CalendarService.monthGrid(DateTime(2026, 12), 1);
      expect(monday.first, DateTime(2026, 11, 30));
      expect(monday.last, DateTime(2027, 1, 3));
      expect(monday.length, 35);
      final sunday = CalendarService.monthGrid(DateTime(2026, 12), 0);
      expect(sunday.first, DateTime(2026, 11, 29));
      expect(sunday.last, DateTime(2027, 1, 2));

      // February 2027 starts on a Monday: no week before it.
      expect(
        CalendarService.monthGrid(DateTime(2027, 2), 1).first,
        DateTime(2027, 2, 1),
      );
      final week = CalendarService.weekOf(DateTime(2026, 12, 4), 1);
      expect(week.first, DateTime(2026, 11, 30));
      expect(week.last, DateTime(2026, 12, 6));
    });
  });

  group('settings', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      CalendarSettings.instance.reset();
    });

    test('on by default, kept, and the date key checked', () async {
      final settings = CalendarSettings.instance;
      await settings.load();
      expect(settings.enabled, isTrue);
      expect(settings.dateKey, 'date');

      await settings.setEnabled(false);
      expect(await settings.setDateKey(' event '), 'event');
      expect(await settings.setDateKey('two words'), 'date');
      expect(await settings.setDateKey('daily'), 'date', reason: "the app's");
      await settings.setDateKey('event');

      settings.reset();
      await settings.load();
      expect(settings.enabled, isFalse);
      expect(settings.dateKey, 'event');
    });
  });

  group('days', () {
    setUp(_openDb);
    tearDown(_closeDb);

    test('daily notes, tasks, dated, created and modified notes', () async {
      await _december();
      final days = await CalendarService(
        db,
      ).load(DateTime(2026, 11, 30), DateTime(2027, 1, 3));

      expect(days['2026-12-02']!.dailyNoteId, 'd2');
      expect(
        days['2026-12-02']!.created,
        isEmpty,
        reason: 'the daily note is the dot',
      );

      final first = days['2026-12-01']!;
      expect(first.openTasks, 1);
      expect(first.hasOverdue(now), isTrue);

      final fourth = days['2026-12-04']!;
      expect([for (final t in fourth.tasks) t.label], ['call', 'sent']);
      expect(fourth.openTasks, 1, reason: 'the template task is left out');
      expect(fourth.hasOverdue(now), isFalse);
      expect([for (final n in fourth.modified) n.id], ['w']);

      expect([for (final n in days['2026-12-03']!.created) n.id], ['fresh']);
      expect(days['2026-12-03']!.modified, isEmpty, reason: 'made that day');
      expect([for (final n in days['2026-12-24']!.dated) n.title], ['Party']);
      expect(days['2026-12-10']!.openTasks, 1);
      expect(days.containsKey('2026-12-05'), isFalse);

      // Another key dates the notes.
      await BlockPropertyDatabase.setValue(db, 'fresh', 'event', '2026-12-05');
      final other = await CalendarService(
        db,
      ).load(DateTime(2026, 12), DateTime(2026, 12, 31), dateKey: 'Event');
      expect([for (final n in other['2026-12-05']!.dated) n.id], ['fresh']);
      expect(other.containsKey('2026-12-24'), isFalse);
    });
  });

  group('the page', () {
    setUp(_openDb);
    tearDown(_closeDb);

    Future<List<String>> pump(WidgetTester tester, {DateTime? day}) async {
      final opened = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CalendarPage(
            now: () => now,
            initialDay: day,
            onOpenNote: (id) async => opened.add(id),
          ),
        ),
      );
      await settle(tester);
      return opened;
    }

    testWidgets('a month with its marks, and a day under it', (tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(_december);
      final opened = await pump(tester);

      expect(find.text('December 2026'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('calendar-daily-2026-12-02')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('calendar-tasks-2026-12-01')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('calendar-dated-2026-12-24-party')),
        findsOneWidget,
      );
      // Today is chosen: its tasks are listed, the done one too.
      expect(find.text('call'), findsOneWidget);
      expect(find.text('sent'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('calendar-task-check-w-2')));
      await settle(tester);
      late String type;
      await tester.runAsync(() async {
        type =
            (await db.query(
                  'block',
                  where: 'id = ?',
                  whereArgs: ['w-2'],
                )).single['type']
                as String;
      });
      expect(type, 'todoDone');

      await tester.tap(find.byKey(const ValueKey('calendar-day-2026-12-24')));
      await settle(tester);
      expect(
        find.byKey(const ValueKey('calendar-section-dated')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('calendar-note-party')));
      await settle(tester);
      expect(opened, ['party']);

      await tester.tap(find.byKey(const ValueKey('calendar-next')));
      await settle(tester);
      expect(find.text('January 2027'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('calendar-today')));
      await settle(tester);
      expect(find.text('December 2026'), findsOneWidget);
    });

    testWidgets("a day's daily note opens, saved once written in (#219)", (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final opened = await pump(tester, day: DateTime(2026, 12, 7));

      expect(find.text('Write the note of this day'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('calendar-daily-note')));
      await settle(tester);
      expect(opened, hasLength(1));
      // A draft: nothing is written until the editor's first save finds text.
      expect(DailyNoteService.instance.draftOf(opened.single)?.key, '2026-12-07');
      late String? day;
      await tester.runAsync(
        () async =>
            day = await BlockPropertyDatabase.getValue(
              db,
              opened.single,
              'daily',
            ),
      );
      expect(day, isNull);
      expect(
        find.byKey(const ValueKey('calendar-daily-2026-12-07')),
        findsNothing,
      );
      expect(find.text('Write the note of this day'), findsOneWidget);
    });

    testWidgets('a week on a narrow screen', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(_december);
      await pump(tester);

      await tester.tap(find.byKey(const ValueKey('calendar-week-toggle')));
      await settle(tester);
      expect(CalendarSettings.instance.weekView, isTrue);
      expect(
        find.byKey(const ValueKey('calendar-day-2026-12-04')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('calendar-day-2026-12-10')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('calendar-next')));
      await settle(tester);
      expect(
        find.byKey(const ValueKey('calendar-day-2026-12-10')),
        findsOneWidget,
      );
    });

    testWidgets('the settings turn it off', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder:
                (context) => TextButton(
                  onPressed: () => CalendarSettingsDialog.show(context),
                  child: const Text('open'),
                ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('calendar-enabled')));
      await tester.pump();
      expect(CalendarSettings.instance.enabled, isFalse);

      await tester.tap(find.byKey(const ValueKey('calendar-enabled')));
      await tester.pump();
      expect(CalendarSettings.instance.enabled, isTrue);
      await tester.enterText(
        find.byKey(const ValueKey('calendar-date-key')),
        'two words',
      );
      await tester.tap(find.byKey(const ValueKey('calendar-settings-done')));
      await tester.pump();
      expect(
        find.text('One word, without spaces, colons or #.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('calendar-date-key')),
        'event',
      );
      await tester.tap(find.byKey(const ValueKey('calendar-settings-done')));
      await tester.pumpAndSettle();
      expect(CalendarSettings.instance.dateKey, 'event');
      expect(find.byType(CalendarSettingsDialog), findsNothing);
    });
  });

  group('a daily note', () {
    setUp(_openDb);
    tearDown(_closeDb);

    BlockNode node(String id, BlockType type, String text, double order) {
      final t = DateTime(2026, 12, 2);
      return BlockNode(
        id: id,
        parentId: type == BlockType.note ? null : 'd2',
        type: type,
        order: order,
        blockContent: BlockContent(
          id: 'c-$id',
          blockId: id,
          content: text,
          createdAt: t,
          updatedAt: t,
        ),
        children: type == BlockType.note ? [] : null,
        createdAt: t,
        updatedAt: t,
      );
    }

    testWidgets('opens its day in the calendar, while it is on', (
      tester,
    ) async {
      await tester.runAsync(_december);
      final note = node('d2', BlockType.note, '2026-12-02', 0);
      note.children!.addAll([
        node('d2-t', BlockType.heading1, '2026-12-02', 0),
        node('d2-1', BlockType.paragraph, 'wrote', 1),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Editor(node: note),
        ),
      );
      await settle(tester);
      final button = find.byKey(const ValueKey('open-calendar-day'));
      expect(button, findsOneWidget);

      await CalendarSettings.instance.setEnabled(false);
      await tester.pump();
      expect(button, findsNothing);
      await CalendarSettings.instance.setEnabled(true);
      await tester.pump();

      await tester.tap(button);
      await settle(tester);
      expect(find.byType(CalendarPage), findsOneWidget);
      expect(
        find.text('Wednesday, December 2, 2026'),
        findsOneWidget,
        reason: 'its day is chosen',
      );
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    });
  });
}

Future<void> settle(WidgetTester tester, {int rounds = 10}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}
