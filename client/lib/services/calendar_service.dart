import 'package:Cephal/models/block.dart';
import 'package:Cephal/query/query_syntax.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/template_service.dart';
import 'package:Cephal/utils/task_due.dart';

import 'package:sqflite/sqflite.dart';

/// A note shown in the calendar.
class CalendarNote {
  const CalendarNote(this.id, this.title);

  final String id;
  final String title;
}

/// A to-do item due on a day of the calendar.
class CalendarTask {
  const CalendarTask({
    required this.blockId,
    required this.noteId,
    required this.noteTitle,
    required this.text,
    required this.done,
    required this.due,
  });

  final String blockId;
  final String noteId;
  final String noteTitle;

  /// The item's text, `@date` included.
  final String text;
  final bool done;
  final TaskDue due;

  /// The text without its `@date`.
  String get label => TaskDue.withDue(text, null).trim();

  bool isOverdue(DateTime now) => !done && due.isOverdue(now);
}

/// What one day of the calendar holds (FR-8.7).
class CalendarDay {
  CalendarDay(this.day);

  /// Midnight of the day.
  final DateTime day;

  /// Its daily note (FR-4.11), when it has one.
  String? dailyNoteId;

  /// The to-do items due that day, done ones included.
  final List<CalendarTask> tasks = [];

  /// The notes whose date property falls on that day.
  final List<CalendarNote> dated = [];

  /// The notes created that day, its daily note left out.
  final List<CalendarNote> created = [];

  /// The notes changed that day and not created then, its daily note left
  /// out.
  final List<CalendarNote> modified = [];

  int get openTasks => tasks.where((t) => !t.done).length;

  bool hasOverdue(DateTime now) => tasks.any((t) => t.isOverdue(now));

  /// Notes were written that day.
  bool get touched => created.isNotEmpty || modified.isNotEmpty;

  bool get isEmpty =>
      dailyNoteId == null && tasks.isEmpty && dated.isEmpty && !touched;
}

/// Reads what the calendar shows (FR-8.7) for a range of days: daily notes,
/// tasks due, notes created or modified, notes dated by a property.
/// Templates are left out, and the trash is outside the tables it reads.
///
/// A note "modified" on a day is one with a block last changed that day: the
/// database keeps the last change of each block, not every change.
class CalendarService {
  CalendarService(this.db);

  final DatabaseExecutor db;

  /// The days from [from] to [to] (both included), by
  /// [DailyNoteService.dayKey]; a day with nothing has no entry. [dateKey]
  /// is the property that dates a note.
  Future<Map<String, CalendarDay>> load(
    DateTime from,
    DateTime to, {
    String dateKey = 'date',
  }) async {
    final first = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day + 1);
    final fromKey = DailyNoteService.dayKey(first);
    final toKey = DailyNoteService.dayKey(
      DateTime(end.year, end.month, end.day - 1),
    );
    final start = first.millisecondsSinceEpoch;
    final stop = end.millisecondsSinceEpoch;
    final days = <String, CalendarDay>{};
    CalendarDay dayOf(DateTime t) => days.putIfAbsent(
      DailyNoteService.dayKey(t),
      () => CalendarDay(DateTime(t.year, t.month, t.day)),
    );
    bool inRange(DateTime t) => !t.isBefore(first) && t.isBefore(end);

    final templates = await _templates();
    final titles = <String, String>{};

    // Daily notes: the property holds the day.
    final daily = await db.rawQuery(
      '''
      SELECT p.block_id AS id, p.value AS day FROM block_property p
      JOIN block b ON b.id = p.block_id
      WHERE p.key = ? AND b.type = 'note' AND p.value >= ? AND p.value <= ?
      ORDER BY b.created_at ASC
      ''',
      [BlockPropertyDatabase.keyDaily, fromKey, toKey],
    );
    final dailyIds = <String>{};
    for (final r in daily) {
      final day = QueryDay.tryParse(r['day'] as String);
      if (day == null) continue;
      final entry = dayOf(day.start);
      entry.dailyNoteId ??= r['id'] as String;
      dailyIds.add(r['id'] as String);
    }

    // Tasks: their `@date` is in their text.
    final tasks = await db.rawQuery('''
      WITH RECURSIVE
      ${NoteTreeSql.blockNoteWhere("b.type IN ('todoItem', 'todoDone')")}
      SELECT b.id AS id, b.type AS type, bc.content AS text,
             bn.note_id AS note_id, nbc.content AS note_title
      FROM block_note bn
      CROSS JOIN block b ON b.id = bn.block_id
      JOIN block_content bc ON bc.block_id = b.id
      LEFT JOIN block_content nbc ON nbc.block_id = bn.note_id
      WHERE bc.content LIKE '%@%'
    ''');
    for (final r in tasks) {
      final noteId = r['note_id'] as String;
      if (templates.contains(noteId)) continue;
      final text = (r['text'] as String?) ?? '';
      final due = TaskDue.parse(text);
      if (due == null || !inRange(due.date)) continue;
      dayOf(due.date).tasks.add(
        CalendarTask(
          blockId: r['id'] as String,
          noteId: noteId,
          noteTitle: ((r['note_title'] as String?) ?? '').trim(),
          text: text,
          done: r['type'] == BlockType.todoDone.name,
          due: due,
        ),
      );
    }

    // Notes created in the range.
    final created = await db.rawQuery(
      '''
      SELECT n.id AS id, n.created_at AS at, bc.content AS title
      FROM block n LEFT JOIN block_content bc ON bc.block_id = n.id
      WHERE n.type = 'note' AND n.created_at >= ? AND n.created_at < ?
      ''',
      [start, stop],
    );
    final createdOn = <String, String>{};
    for (final r in created) {
      final id = r['id'] as String;
      titles[id] = ((r['title'] as String?) ?? '').trim();
      if (templates.contains(id) || dailyIds.contains(id)) continue;
      final at = _time(r['at']);
      createdOn[id] = DailyNoteService.dayKey(at);
      dayOf(at).created.add(CalendarNote(id, titles[id]!));
    }

    // Notes with a block (or the note itself) last changed in the range.
    final changed = await db.rawQuery(
      '''
      WITH RECURSIVE touched(id, at) AS (
        SELECT b.id, MAX(b.updated_at, COALESCE(bc.updated_at, 0))
        FROM block b LEFT JOIN block_content bc ON bc.block_id = b.id
        WHERE (b.updated_at >= ?1 AND b.updated_at < ?2)
           OR (bc.updated_at >= ?1 AND bc.updated_at < ?2)
      ),
      ${NoteTreeSql.blockNote('SELECT id FROM touched')}
      SELECT n.id AS id, t.at AS at, nbc.content AS title
      FROM touched t
      LEFT JOIN block_note bn ON bn.block_id = t.id
      JOIN block n ON n.id = COALESCE(bn.note_id, t.id) AND n.type = 'note'
      LEFT JOIN block_content nbc ON nbc.block_id = n.id
      ''',
      [start, stop],
    );
    final modifiedOn = <String, Set<String>>{};
    for (final r in changed) {
      final id = r['id'] as String;
      if (templates.contains(id) || dailyIds.contains(id)) continue;
      final at = _time(r['at']);
      if (!inRange(at)) continue;
      final key = DailyNoteService.dayKey(at);
      if (createdOn[id] == key) continue;
      if (!(modifiedOn[key] ??= {}).add(id)) continue;
      dayOf(
        at,
      ).modified.add(CalendarNote(id, ((r['title'] as String?) ?? '').trim()));
    }

    // Notes dated by their property.
    if (!BlockPropertyDatabase.internalKeys.contains(dateKey.toLowerCase())) {
      final dated = await db.rawQuery(
        '''
        SELECT p.block_id AS id, p.value AS value, bc.content AS title
        FROM block_property p
        JOIN block b ON b.id = p.block_id AND b.type = 'note'
        LEFT JOIN block_content bc ON bc.block_id = b.id
        WHERE p.key = ? COLLATE NOCASE
        ''',
        [dateKey],
      );
      for (final r in dated) {
        final id = r['id'] as String;
        if (templates.contains(id)) continue;
        final day = QueryDay.leading((r['value'] as String?) ?? '');
        if (day == null || !inRange(day.start)) continue;
        dayOf(
          day.start,
        ).dated.add(CalendarNote(id, ((r['title'] as String?) ?? '').trim()));
      }
    }

    for (final day in days.values) {
      day.tasks.sort((a, b) {
        final c = a.due.dueAt.compareTo(b.due.dueAt);
        return c != 0 ? c : a.label.compareTo(b.label);
      });
      for (final list in [day.dated, day.created, day.modified]) {
        list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      }
    }
    return days;
  }

  Future<Set<String>> _templates() async {
    final rows = await db.rawQuery(
      'WITH RECURSIVE ${TemplateService.templateTreeSql} '
      'SELECT id FROM template_tree',
    );
    return {for (final r in rows) r['id'] as String};
  }

  static DateTime _time(Object? millis) =>
      DateTime.fromMillisecondsSinceEpoch((millis as num?)?.toInt() ?? 0);

  /// The days a month grid shows for [month]: whole weeks starting on
  /// [firstWeekday] (0 = Sunday, as `MaterialLocalizations` gives it), from
  /// the week of the 1st to the week of the last day.
  static List<DateTime> monthGrid(DateTime month, int firstWeekday) {
    final first = DateTime(month.year, month.month, 1);
    final last = DateTime(month.year, month.month + 1, 0);
    final start = weekStart(first, firstWeekday);
    final days = <DateTime>[];
    for (var d = start; ; d = DateTime(d.year, d.month, d.day + 1)) {
      days.add(d);
      if (days.length % 7 == 0 && !d.isBefore(last)) break;
    }
    return days;
  }

  /// The seven days of the week holding [day].
  static List<DateTime> weekOf(DateTime day, int firstWeekday) {
    final start = weekStart(day, firstWeekday);
    return [
      for (var i = 0; i < 7; i++)
        DateTime(start.year, start.month, start.day + i),
    ];
  }

  /// The first day of the week holding [day].
  static DateTime weekStart(DateTime day, int firstWeekday) {
    // DateTime.weekday: Monday 1 ... Sunday 7; firstWeekday: Sunday 0.
    final back = (day.weekday % 7 - firstWeekday) % 7;
    return DateTime(day.year, day.month, day.day - back);
  }
}
