import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/task_reminders.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

class FakeBackend implements ReminderBackend {
  void Function(String noteId)? onTap;
  String? launch;
  bool grant = true;
  int permissionAsks = 0;
  final List<List<Reminder>> plans = [];

  List<Reminder> get last => plans.last;

  @override
  Future<void> init(void Function(String noteId) onTap) async =>
      this.onTap = onTap;

  @override
  Future<String?> launchNoteId() async => launch;

  @override
  Future<bool> requestPermission() async {
    permissionAsks++;
    return grant;
  }

  @override
  Future<void> replaceAll(List<Reminder> reminders) async =>
      plans.add(reminders);
}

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

final now = DateTime(2026, 11, 23, 10);

TaskReminders _reminders(
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  Duration debounce = const Duration(seconds: 2),
}) => TaskReminders(
  backend: backend,
  locale: () => locale,
  clock: () => now,
  debounce: debounce,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TaskReminders.current = null;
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
    TaskReminders.current = null;
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  group('what is planned', () {
    test('open tasks with a due date still ahead, soonest first', () async {
      await _note('a', 'Alpha', [
        ('todoItem', 'later @2026-12-24 08:00'),
        ('todoItem', 'sooner @2026-11-24 15:30'),
        ('todoItem', 'no date'),
        ('todoItem', 'past @2026-11-01'),
        ('todoDone', 'finished @2026-12-01'),
        ('paragraph', 'plain @2026-12-01'),
        ('listItem', 'bullet @2026-12-01'),
      ]);
      final backend = FakeBackend();
      final plan = await _reminders(backend).plan();

      expect(plan.map((r) => r.title), ['sooner', 'later']);
      expect(plan.map((r) => r.at), [
        DateTime(2026, 11, 24, 15, 30),
        DateTime(2026, 12, 24, 8),
      ]);
      expect(plan.first.noteId, 'a');
      expect(plan.first.blockId, 'a-2');
    });

    test('a date alone is reminded at 9 in the morning', () async {
      await _note('a', 'Alpha', [('todoItem', 'pay @2026-11-30')]);
      final plan = await _reminders(FakeBackend()).plan();

      expect(plan.single.at, DateTime(2026, 11, 30, 9));
    });

    test(
      'today: a time still ahead counts, one that has passed does not',
      () async {
        await _note('a', 'Alpha', [
          ('todoItem', 'this evening @2026-11-23 18:00'),
          ('todoItem', 'this morning @2026-11-23 08:00'),
          ('todoItem', 'today, date alone @2026-11-23'),
        ]);
        final plan = await _reminders(FakeBackend()).plan();

        // The date alone means 9:00, which has passed at 10:00.
        expect(plan.map((r) => r.title), ['this evening']);
      },
    );

    test('the title is the task, the body names the note', () async {
      await _note('a', 'Groceries', [
        ('todoItem', 'buy @2026-12-01 14:30 milk'),
      ]);
      final r = (await _reminders(FakeBackend()).plan()).single;

      expect(r.title, 'buy milk');
      expect(r.body, 'Task due · Groceries');
    });

    test('in the language of the app', () async {
      await _note('a', 'Courses', [
        ('todoItem', 'acheter @2026-12-01 14:30 du lait'),
      ]);
      final r =
          (await _reminders(FakeBackend(), locale: const Locale('fr')).plan())
              .single;

      expect(r.body, 'Tâche à faire · Courses');
    });

    test('a task that is only a date has the generic title', () async {
      await _note('a', 'Alpha', [('todoItem', '@2026-12-01 14:30')]);
      expect((await _reminders(FakeBackend()).plan()).single.title, 'Task due');
    });

    test('nothing for a note in the trash', () async {
      await _note('a', 'Alpha', [('todoItem', 'x @2026-12-01 10:00')]);
      await _note('b', 'Beta', [('todoItem', 'y @2026-12-02 10:00')]);
      await TrashService.instance.moveToTrash('a');

      expect((await _reminders(FakeBackend()).plan()).map((r) => r.title), [
        'y',
      ]);
    });

    test('at most 60, the soonest', () async {
      await _note('a', 'Alpha', [
        for (var i = 0; i < 70; i++)
          (
            'todoItem',
            't$i @${DateTime(2027, 1, 1).add(Duration(days: i)).toIso8601String().substring(0, 10)} 12:00',
          ),
      ]);
      final plan = await _reminders(FakeBackend()).plan();

      expect(plan, hasLength(TaskReminders.maxReminders));
      expect(plan.first.title, 't0');
      expect(plan.last.title, 't59');
    });

    test('every notification has its own positive id', () async {
      await _note('a', 'Alpha', [
        for (var i = 0; i < 30; i++)
          (
            'todoItem',
            't$i @2027-01-${(i % 28 + 1).toString().padLeft(2, '0')} 12:00',
          ),
      ]);
      final plan = await _reminders(FakeBackend()).plan();

      expect(plan.map((r) => r.id).toSet(), hasLength(plan.length));
      expect(plan.every((r) => r.id > 0 && r.id <= 0x7FFFFFFF), isTrue);
      // Stable: the same block always gets the same id.
      expect(
        TaskReminders.notificationId('a-1'),
        TaskReminders.notificationId('a-1'),
      );
      expect(
        TaskReminders.notificationId('a-1'),
        isNot(TaskReminders.notificationId('a-2')),
      );
    });
  });

  group('scheduling', () {
    test('hands the plan to the platform', () async {
      await _note('a', 'Alpha', [('todoItem', 'x @2026-12-01 10:00')]);
      final backend = FakeBackend();
      final r = _reminders(backend);
      await r.load();
      await r.resync();

      expect(backend.last.map((x) => x.title), ['x']);
      expect(r.scheduledCount, 1);
    });

    test(
      'asks for the right to notify once, when there is a reminder',
      () async {
        final backend = FakeBackend();
        final r = _reminders(backend);
        await r.load();

        await r.resync();
        expect(backend.permissionAsks, 0, reason: 'nothing to remind of yet');

        await _note('a', 'Alpha', [('todoItem', 'x @2026-12-01 10:00')]);
        await r.resync();
        await r.resync();
        expect(backend.permissionAsks, 1);
        expect(r.permissionDenied, isFalse);

        // Asked once for good: a new launch does not ask again.
        final again = _reminders(backend);
        await again.load();
        await again.resync();
        expect(backend.permissionAsks, 1);
      },
    );

    test('a refusal schedules nothing and is shown', () async {
      await _note('a', 'Alpha', [('todoItem', 'x @2026-12-01 10:00')]);
      final backend = FakeBackend()..grant = false;
      final r = _reminders(backend);
      await r.load();
      await r.resync();

      expect(r.permissionDenied, isTrue);
      expect(backend.last, isEmpty);
      expect(r.scheduledCount, 0);

      // The user allowed it in the system settings and asks again.
      backend.grant = true;
      await r.askAgain();
      expect(r.permissionDenied, isFalse);
      expect(backend.last, hasLength(1));
    });

    test(
      'switched off, everything is cancelled and nothing is asked',
      () async {
        await _note('a', 'Alpha', [('todoItem', 'x @2026-12-01 10:00')]);
        final backend = FakeBackend();
        final r = _reminders(backend);
        await r.load();
        await r.setEnabled(false);

        expect(r.enabled, isFalse);
        expect(backend.last, isEmpty);
        expect(backend.permissionAsks, 0);

        await r.setEnabled(true);
        expect(backend.last, hasLength(1));
        // The choice is kept.
        final again = _reminders(backend);
        await again.load();
        expect(again.enabled, isTrue);
        await again.setEnabled(false);
        final third = _reminders(backend);
        await third.load();
        expect(third.enabled, isFalse);
      },
    );

    test(
      'a reminder is cancelled when its task is checked, deleted or loses its date',
      () async {
        await _note('a', 'Alpha', [
          ('todoItem', 'one @2026-12-01 10:00'),
          ('todoItem', 'two @2026-12-02 10:00'),
          ('todoItem', 'three @2026-12-03 10:00'),
        ]);
        final backend = FakeBackend();
        final r = _reminders(backend);
        await r.load();
        await r.resync();
        expect(backend.last.map((x) => x.title), ['one', 'two', 'three']);

        await TaskService.instance.setDone('a-1', true);
        await db.update(
          'block_content',
          {'content': 'two'},
          where: 'block_id = ?',
          whereArgs: ['a-2'],
        );
        await r.resync();
        expect(backend.last.map((x) => x.title), ['three']);

        await db.delete('block', where: 'id = ?', whereArgs: ['a-3']);
        await r.resync();
        expect(backend.last, isEmpty);
      },
    );

    test('a failing platform does not break the app', () async {
      await _note('a', 'Alpha', [('todoItem', 'x @2026-12-01 10:00')]);
      final r = TaskReminders(
        backend: _Throwing(),
        locale: () => const Locale('en'),
        clock: () => now,
      );
      await r.load();
      await r.resync();

      expect(r.scheduledCount, 0);
    });
  });

  group('asking to plan again', () {
    test('many requests make one plan, after a moment', () async {
      await _note('a', 'Alpha', [('todoItem', 'x @2026-12-01 10:00')]);
      final backend = FakeBackend();
      final r = _reminders(backend, debounce: const Duration(milliseconds: 80));
      await r.load();
      TaskReminders.current = r;

      TaskReminders.requestResync();
      TaskReminders.requestResync();
      TaskReminders.requestResync();
      expect(backend.plans, isEmpty);

      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(backend.plans, hasLength(1));
    });

    test('without a running service, a request does nothing', () {
      TaskReminders.current = null;
      expect(TaskReminders.requestResync, returnsNormally);
    });
  });

  group('tapping a notification', () {
    test('opens its note', () async {
      final backend = FakeBackend();
      final r = _reminders(backend);
      await r.load();
      final opened = <String>[];
      r.onOpenNote = opened.add;

      backend.onTap!('note-1');

      expect(opened, ['note-1']);
    });

    test('a tap before the home screen is ready waits for it', () async {
      final backend = FakeBackend();
      final r = _reminders(backend);
      await r.load();
      backend.onTap!('note-1');

      final opened = <String>[];
      r.onOpenNote = opened.add;
      expect(opened, ['note-1']);
      r.onOpenNote = opened.add;
      expect(opened, ['note-1'], reason: 'only once');
    });

    test('the notification that launched the app opens its note', () async {
      final backend = FakeBackend()..launch = 'note-9';
      final r = _reminders(backend);
      await r.load();

      final opened = <String>[];
      r.onOpenNote = opened.add;
      expect(opened, ['note-9']);
    });
  });
}

class _Throwing implements ReminderBackend {
  @override
  Future<void> init(void Function(String noteId) onTap) async {}
  @override
  Future<String?> launchNoteId() async => null;
  @override
  Future<bool> requestPermission() async =>
      throw StateError('no notifications');
  @override
  Future<void> replaceAll(List<Reminder> reminders) async =>
      throw StateError('no notifications');
}
