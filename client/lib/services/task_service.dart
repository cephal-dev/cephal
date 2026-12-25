import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/services/task_reminders.dart';
import 'package:Cephal/services/template_service.dart';
import 'package:Cephal/utils/task_due.dart';

import 'package:sqflite/sqflite.dart';

/// A to-do item, with the note it is in (FR-3.20 to FR-3.22).
class TaskEntry {
  TaskEntry({
    required this.blockId,
    required this.noteId,
    required this.noteTitle,
    required this.text,
    required this.done,
    required this.order,
    required this.tags,
    this.parentId,
    this.depth = 0,
  }) : due = TaskDue.parse(text);

  final String blockId;
  final String noteId;
  final String noteTitle;

  /// The text of the block, `@date` included.
  final String text;
  final bool done;
  final double order;

  /// Tags written in the item, lowercase, without `#`.
  final List<String> tags;

  /// The block it is nested under (FR-3.28), and how deep it is shown: a
  /// sub-task is listed under its parent task when that one is listed too.
  final String? parentId;
  final int depth;
  final TaskDue? due;

  /// The text without its `@date`, for a list that shows the date apart.
  String get label {
    final d = due;
    if (d == null) return text;
    return TaskDue.withDue(text, null).trim();
  }
}

/// The to-do items of one note.
class TaskGroup {
  const TaskGroup(this.noteId, this.noteTitle, this.tasks);
  final String noteId;
  final String noteTitle;
  final List<TaskEntry> tasks;
}

/// Reads and ticks to-do items across notes (FR-3.21).
class TaskService {
  TaskService._();
  static final TaskService instance = TaskService._();

  Future<Database> get _db => BlockDatabase.instance.database;

  /// The to-do items of every note, grouped by note (by title), each group
  /// ordered by due date (those with none last) then by position.
  ///
  /// Only unchecked ones unless [includeDone]. With a [tag], only items that
  /// carry it or one of its nested tags. Notes in the trash are not there: the
  /// trash holds them outside the tables this reads.
  Future<List<TaskGroup>> load({bool includeDone = false, String? tag}) async {
    final db = await _db;
    final types = [
      BlockType.todoItem.name,
      if (includeDone) BlockType.todoDone.name,
    ];
    final marks = List.filled(types.length, '?').join(',');
    // The to-do items of templates are not tasks (FR-6.7). One walk up to the
    // note (as `NoteTreeSql.blockNoteWhere`) that carries what is known of
    // the item, so that nothing is looked up twice.
    final rows = await db.rawQuery('''
      WITH RECURSIVE ${TemplateService.templateTreeSql},
      todo_walk(id, type, ord, parent_id, list_ord, at, at_type, depth) AS (
        SELECT b.id, b.type, b."order",
               -- A list of to-dos is not a parent: the block it is in is
               -- (FR-3.32), and its place is the items' place in the note.
               CASE WHEN p.type = 'todoList' THEN p.parent_id ELSE p.id END,
               CASE WHEN p.type = 'todoList' THEN p."order" END,
               b.parent_id, p.type, 1
        FROM block b CROSS JOIN block p ON p.id = b.parent_id
        WHERE b.type IN ($marks)
        UNION ALL
        SELECT w.id, w.type, w.ord, w.parent_id, w.list_ord,
               p.parent_id, q.type, w.depth + 1
        FROM todo_walk w
        CROSS JOIN block p ON p.id = w.at
        CROSS JOIN block q ON q.id = p.parent_id
        WHERE w.at_type NOT IN ('note', 'folder')
          AND w.depth < ${NoteTreeSql.maxDepth}
      )
      SELECT w.id AS id, w.type AS type, w.ord AS ord,
             w.parent_id AS parent_id, w.list_ord AS list_ord,
             bc.content AS text, w.at AS note_id, nbc.content AS note_title
      FROM todo_walk w
      CROSS JOIN block_content bc ON bc.block_id = w.id
      LEFT JOIN block_content nbc ON nbc.block_id = w.at
      WHERE w.at_type = 'note'
        AND w.at NOT IN (SELECT id FROM template_tree)
    ''', types);

    // Their tags only: the other blocks carry most of them.
    final tagsOf = <String, List<String>>{};
    for (final r in await db.rawQuery('''
      SELECT t.block_id AS block_id, t.tag AS tag
      FROM block b CROSS JOIN block_tags t ON t.block_id = b.id
      WHERE b.type IN ($marks)
    ''', types)) {
      (tagsOf[r['block_id'] as String] ??= []).add(r['tag'] as String);
    }

    final wanted = tag?.toLowerCase();
    final byNote = <String, List<TaskEntry>>{};
    // The place of an item's list among its siblings, for items in one.
    final listOrder = <String, double>{};
    final titles = <String, String>{};
    for (final r in rows) {
      final id = r['id'] as String;
      final tags = tagsOf[id] ?? const <String>[];
      if (wanted != null &&
          !tags.any((t) => t == wanted || t.startsWith('$wanted/'))) {
        continue;
      }
      final noteId = r['note_id'] as String;
      if (r['list_ord'] case final num o) listOrder[id] = o.toDouble();
      titles[noteId] = ((r['note_title'] as String?) ?? '').trim();
      (byNote[noteId] ??= []).add(
        TaskEntry(
          blockId: id,
          noteId: noteId,
          noteTitle: titles[noteId]!,
          text: (r['text'] as String?) ?? '',
          done: r['type'] == BlockType.todoDone.name,
          order: (r['ord'] as num).toDouble(),
          tags: tags,
          parentId: r['parent_id'] as String?,
        ),
      );
    }

    for (final tasks in byNote.values) {
      tasks.sort((a, b) {
        if (a.done != b.done) return a.done ? 1 : -1;
        final da = a.due?.dueAt;
        final dbb = b.due?.dueAt;
        if (da != null && dbb != null) {
          final c = da.compareTo(dbb);
          if (c != 0) return c;
        } else if (da != null) {
          return -1;
        } else if (dbb != null) {
          return 1;
        }
        final la = listOrder[a.blockId];
        final lb = listOrder[b.blockId];
        final c = (la ?? a.order).compareTo(lb ?? b.order);
        if (c != 0) return c;
        return (la == null ? -1.0 : a.order).compareTo(
          lb == null ? -1.0 : b.order,
        );
      });
    }
    final groups = [
      for (final e in byNote.entries)
        (
          title: titles[e.key]!.toLowerCase(),
          group: TaskGroup(e.key, titles[e.key]!, _nested(e.value)),
        ),
    ]..sort((a, b) => a.title.compareTo(b.title));
    return [for (final g in groups) g.group];
  }

  /// [tasks] (already sorted) with each sub-task right after its parent
  /// task, deeper, when that parent is listed too (FR-3.28).
  static List<TaskEntry> _nested(List<TaskEntry> tasks) {
    final listed = {for (final t in tasks) t.blockId};
    final under = <String, List<TaskEntry>>{};
    final top = <TaskEntry>[];
    for (final t in tasks) {
      final parent = t.parentId;
      if (parent != null && parent != t.blockId && listed.contains(parent)) {
        (under[parent] ??= []).add(t);
      } else {
        top.add(t);
      }
    }
    final out = <TaskEntry>[];
    final seen = <String>{};
    void add(TaskEntry t, int depth) {
      if (!seen.add(t.blockId)) return;
      out.add(
        depth == t.depth
            ? t
            : TaskEntry(
              blockId: t.blockId,
              noteId: t.noteId,
              noteTitle: t.noteTitle,
              text: t.text,
              done: t.done,
              order: t.order,
              tags: t.tags,
              parentId: t.parentId,
              depth: depth,
            ),
      );
      for (final child in under[t.blockId] ?? const <TaskEntry>[]) {
        add(child, depth + 1);
      }
    }

    top.forEach((t) => add(t, 0));
    // Tasks in a cycle (a merge not repaired yet) are not lost.
    for (final t in tasks) {
      add(t, 0);
    }
    return out;
  }

  /// The tags carried by to-do items, for the filter of the tasks view.
  Future<List<String>> tags({bool includeDone = false}) async {
    final groups = await load(includeDone: includeDone);
    return ({
        for (final g in groups)
          for (final t in g.tasks) ...t.tags,
      }.toList()
      ..sort());
  }

  /// Checks or unchecks an item. Open editors of its note reload.
  Future<void> setDone(String blockId, bool done) async {
    final db = await _db;
    final rows = await db.query(
      'block',
      columns: ['parent_id', 'type'],
      where: 'id = ?',
      whereArgs: [blockId],
    );
    if (rows.isEmpty) return;
    final type = rows.first['type'];
    if (type != BlockType.todoItem.name && type != BlockType.todoDone.name) {
      return;
    }
    await db.update(
      'block',
      {
        'type': (done ? BlockType.todoDone : BlockType.todoItem).name,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [blockId],
    );
    final noteId = await BlockDatabase.noteIdOf(db, blockId);
    if (noteId != null) {
      RefactoringEvents.emit(NotesRefactored(changed: {noteId}));
    }
    // An item checked is no longer reminded of; one unchecked is again.
    TaskReminders.requestResync();
  }
}
