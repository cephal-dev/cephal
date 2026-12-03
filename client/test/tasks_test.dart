import 'package:Cephal/components/tasks_page.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/services/task_reminders.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;
final tasks = TaskService.instance;

Future<void> _row(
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

/// A note with a title block and the given (type, text) blocks.
Future<void> _note(
  String id,
  String title,
  List<(String, String)> blocks,
) async {
  await _row(id, 'note', title);
  await _row('$id-t', 'heading1', title, parentId: id, order: 0);
  for (var i = 0; i < blocks.length; i++) {
    await _row(
      '$id-${i + 1}',
      blocks[i].$1,
      blocks[i].$2,
      parentId: id,
      order: i + 1,
    );
  }
}

Future<void> _tag(String block, String tag) =>
    db.insert('block_tags', {'block_id': block, 'tag': tag});

List<String> _labels(List<TaskGroup> groups) => [
  for (final g in groups) ...[
    g.noteTitle,
    for (final t in g.tasks) '  ${t.label}',
  ],
];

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
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  group('TaskService.load', () {
    test('unchecked items of every note, grouped by note title', () async {
      await _note('b', 'Beta', [('todoItem', 'b task'), ('paragraph', 'text')]);
      await _note('a', 'alpha', [
        ('todoItem', 'a task'),
        ('todoDone', 'a done'),
      ]);
      await _note('c', 'Gamma', [('paragraph', 'no task here')]);

      expect(_labels(await tasks.load()), [
        'alpha',
        '  a task',
        'Beta',
        '  b task',
      ]);
    });

    test('checked ones on request, after the open ones', () async {
      await _note('a', 'A', [('todoDone', 'done first'), ('todoItem', 'open')]);

      expect(_labels(await tasks.load(includeDone: true)), [
        'A',
        '  open',
        '  done first',
      ]);
      expect(
        (await tasks.load(includeDone: true)).single.tasks.map((t) => t.done),
        [false, true],
      );
    });

    test('by due date, those without one last, then by position', () async {
      await _note('a', 'A', [
        ('todoItem', 'no date 1'),
        ('todoItem', 'late @2026-12-31'),
        ('todoItem', 'soon @2026-12-01'),
        ('todoItem', 'no date 2'),
        ('todoItem', 'soon at noon @2026-12-01 12:00'),
      ]);

      // A date alone is due at the end of that day, so noon comes before it.
      expect(_labels(await tasks.load()), [
        'A',
        '  soon at noon',
        '  soon',
        '  late',
        '  no date 1',
        '  no date 2',
      ]);
    });

    test('the label leaves the date out, the entry keeps it', () async {
      await _note('a', 'A', [('todoItem', 'pay @2026-12-01 14:30 now')]);
      final t = (await tasks.load()).single.tasks.single;

      expect(t.label, 'pay now');
      expect(t.text, 'pay @2026-12-01 14:30 now');
      expect(t.due!.date, DateTime(2026, 12, 1, 14, 30));
    });

    test('filtered by a tag, nested tags included', () async {
      await _note('a', 'A', [
        ('todoItem', 'home #home'),
        ('todoItem', 'work #work/urgent'),
        ('todoItem', 'none'),
      ]);
      await _tag('a-1', 'home');
      await _tag('a-2', 'work/urgent');

      expect(_labels(await tasks.load(tag: 'home')), ['A', '  home #home']);
      expect(_labels(await tasks.load(tag: 'work')), [
        'A',
        '  work #work/urgent',
      ]);
      expect(_labels(await tasks.load(tag: 'Work/Urgent')), [
        'A',
        '  work #work/urgent',
      ]);
      expect(await tasks.tags(), ['home', 'work/urgent']);
    });

    test(
      'a to-do item outside a note is not listed, nor one in the trash',
      () async {
        await _row('f', 'folder', 'Folder');
        await _row('stray', 'todoItem', 'stray', parentId: 'f');
        await _note('gone', 'Gone', [('todoItem', 'in the trash')]);
        await _note('a', 'A', [('todoItem', 'kept')]);
        await TrashService.instance.moveToTrash('gone');

        expect(_labels(await tasks.load()), ['A', '  kept']);
      },
    );
  });

  group('TaskService.setDone', () {
    test('checks and unchecks, and tells open editors', () async {
      await _note('a', 'A', [('todoItem', 'task')]);
      final events = <NotesRefactored>[];
      final sub = RefactoringEvents.stream.listen(events.add);

      await tasks.setDone('a-1', true);
      expect(
        (await db.query(
          'block',
          where: 'id = ?',
          whereArgs: ['a-1'],
        )).single['type'],
        'todoDone',
      );
      expect(await tasks.load(), isEmpty);

      await tasks.setDone('a-1', false);
      expect(
        (await db.query(
          'block',
          where: 'id = ?',
          whereArgs: ['a-1'],
        )).single['type'],
        'todoItem',
      );
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(events.map((e) => e.changed.single), ['a', 'a']);
    });

    test('leaves anything but a to-do item alone', () async {
      await _note('a', 'A', [('paragraph', 'text')]);
      await tasks.setDone('a-1', true);
      await tasks.setDone('nope', true);

      expect(
        (await db.query(
          'block',
          where: 'id = ?',
          whereArgs: ['a-1'],
        )).single['type'],
        'paragraph',
      );
    });
  });

  group('the tasks page', () {
    late NavigationService nav;
    final opened = <String>[];

    Widget app() => MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: TasksPage(navigationService: nav),
    );

    Future<void> settle(WidgetTester tester, {int rounds = 10}) async {
      for (var i = 0; i < rounds; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    setUp(() {
      opened.clear();
      nav = _FakeNavigation(opened);
    });

    testWidgets('says so when there is no open task', (tester) async {
      await tester.pumpWidget(app());
      await settle(tester);

      expect(find.text('No open task'), findsOneWidget);
    });

    testWidgets('groups by note with a count, and shows the due date', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await _note('a', 'Alpha', [
          ('todoItem', 'one @2020-01-01'),
          ('todoItem', 'two'),
        ]);
        await _note('b', 'Beta', [('todoItem', 'three @2999-05-06 14:30')]);
      });
      await tester.pumpWidget(app());
      await settle(tester);

      expect(find.byKey(const ValueKey('tasks-group-a')), findsOneWidget);
      expect(find.text('2 tasks'), findsOneWidget);
      expect(find.text('1 task'), findsOneWidget);
      expect(find.text('one'), findsOneWidget);
      // The date is shown apart, and a past one is marked.
      expect(find.textContaining('overdue'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('task-due-a-1'))).data,
        contains('overdue'),
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('task-due-b-1'))).data,
        isNot(contains('overdue')),
      );
      expect(find.byKey(const ValueKey('task-due-a-2')), findsNothing);
    });

    testWidgets('ticking an item takes it off the list', (tester) async {
      await tester.runAsync(
        () => _note('a', 'Alpha', [('todoItem', 'one'), ('todoItem', 'two')]),
      );
      await tester.pumpWidget(app());
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey('task-check-a-1')));
      await settle(tester);

      expect(find.text('one'), findsNothing);
      expect(find.text('two'), findsOneWidget);
      await tester.runAsync(() async {
        expect(
          (await db.query(
            'block',
            where: 'id = ?',
            whereArgs: ['a-1'],
          )).single['type'],
          'todoDone',
        );
      });
    });

    testWidgets('checked items can be shown, and unticked again', (
      tester,
    ) async {
      await tester.runAsync(
        () => _note('a', 'Alpha', [('todoDone', 'finished')]),
      );
      await tester.pumpWidget(app());
      await settle(tester);
      expect(find.text('finished'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('tasks-show-done')));
      await settle(tester);
      expect(find.text('finished'), findsOneWidget);
      expect(
        tester
            .widget<Checkbox>(find.byKey(const ValueKey('task-check-a-1')))
            .value,
        isTrue,
      );

      await tester.tap(find.byKey(const ValueKey('task-check-a-1')));
      await settle(tester);
      expect(
        tester
            .widget<Checkbox>(find.byKey(const ValueKey('task-check-a-1')))
            .value,
        isFalse,
      );
    });

    testWidgets('filters by tag', (tester) async {
      await tester.runAsync(() async {
        await _note('a', 'Alpha', [
          ('todoItem', 'home thing #home'),
          ('todoItem', 'other'),
        ]);
        await _tag('a-1', 'home');
      });
      await tester.pumpWidget(app());
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey('tasks-tag-filter')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('#home').last);
      await settle(tester);

      expect(find.text('home thing #home'), findsOneWidget);
      expect(find.text('other'), findsNothing);
    });

    testWidgets('the bell turns the reminders off and on', (tester) async {
      final reminders = TaskReminders(
        backend: _QuietBackend(),
        locale: () => const Locale('en'),
      );
      await tester.runAsync(reminders.load);
      TaskReminders.current = reminders;
      addTearDown(() => TaskReminders.current = null);
      await tester.pumpWidget(app());
      await settle(tester);

      expect(find.byIcon(Icons.notifications_active_outlined), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tasks-reminders')));
      await settle(tester);
      expect(reminders.enabled, isFalse);
      expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tasks-reminders')));
      await settle(tester);
      expect(reminders.enabled, isTrue);
    });

    testWidgets('no bell without a running reminder service', (tester) async {
      TaskReminders.current = null;
      await tester.pumpWidget(app());
      await settle(tester);

      expect(find.byKey(const ValueKey('tasks-reminders')), findsNothing);
    });

    testWidgets('a refusal of the system is shown, and tapping asks again', (
      tester,
    ) async {
      await tester.runAsync(
        () => _note('a', 'Alpha', [('todoItem', 'x @2999-12-01 10:00')]),
      );
      final backend = _QuietBackend()..grant = false;
      final reminders = TaskReminders(
        backend: backend,
        locale: () => const Locale('en'),
      );
      await tester.runAsync(() async {
        await reminders.load();
        await reminders.resync();
      });
      TaskReminders.current = reminders;
      addTearDown(() => TaskReminders.current = null);
      await tester.pumpWidget(app());
      await settle(tester);

      expect(
        find.byKey(const ValueKey('tasks-reminders-denied')),
        findsOneWidget,
      );

      backend.grant = true;
      await tester.tap(find.byKey(const ValueKey('tasks-reminders-denied')));
      await settle(tester, rounds: 20);
      expect(reminders.permissionDenied, isFalse);
      expect(
        find.byKey(const ValueKey('tasks-reminders-denied')),
        findsNothing,
      );
    });

    testWidgets('tapping an item opens its note', (tester) async {
      await tester.runAsync(() => _note('a', 'Alpha', [('todoItem', 'one')]));
      await tester.pumpWidget(app());
      await settle(tester);

      await tester.tap(find.text('one'));
      await settle(tester);

      expect(opened, ['a']);
    });
  });
}

class _QuietBackend implements ReminderBackend {
  bool grant = true;
  @override
  Future<void> init(void Function(String noteId) onTap) async {}
  @override
  Future<String?> launchNoteId() async => null;
  @override
  Future<bool> requestPermission() async => grant;
  @override
  Future<void> replaceAll(List<Reminder> reminders) async {}
}

class _FakeNavigation extends NavigationService {
  _FakeNavigation(this.opened) : super(HomeStateManager());
  final List<String> opened;

  @override
  Future<void> openNoteById(
    BuildContext context,
    String noteId, {
    bool focusBody = false,
  }) async {
    opened.add(noteId);
  }
}
