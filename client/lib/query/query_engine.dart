import 'package:Cephal/models/block.dart';
import 'package:Cephal/query/query_syntax.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/template_service.dart';
import 'package:Cephal/utils/task_due.dart';

import 'package:sqflite/sqflite.dart';

/// One line of a query's result (FR-8.6).
sealed class QueryHit {
  const QueryHit({required this.noteId, required this.noteTitle});

  /// The note to open.
  final String noteId;
  final String noteTitle;
}

class NoteHit extends QueryHit {
  const NoteHit({
    required super.noteId,
    required super.noteTitle,
    required this.folderTitle,
    required this.created,
    required this.modified,
  });

  /// The folder the note is in, null at the root.
  final String? folderTitle;
  final DateTime created;
  final DateTime modified;
}

class TaskHit extends QueryHit {
  const TaskHit({
    required super.noteId,
    required super.noteTitle,
    required this.blockId,
    required this.text,
    required this.done,
    required this.due,
  });

  final String blockId;

  /// The item's text, `@date` included.
  final String text;
  final bool done;
  final TaskDue? due;

  /// The text without its `@date`, shown apart.
  String get label => due == null ? text : TaskDue.withDue(text, null).trim();
}

class BlockHit extends QueryHit {
  const BlockHit({
    required super.noteId,
    required super.noteTitle,
    required this.blockId,
    required this.text,
    required this.type,
  });

  final String blockId;
  final String text;
  final BlockType type;
}

class QueryResult {
  const QueryResult(this.kind, this.hits, this.total);

  final QueryKind kind;

  /// After `limit:`.
  final List<QueryHit> hits;

  /// How many matched before `limit:`.
  final int total;
}

/// Runs a [ParsedQuery] on the database (FR-8.6).
///
/// It reads the items the query lists (every note, every to-do item, or the
/// blocks its words and tags find), works out once what each term needs
/// (the notes a word is in, the blocks a tag is on, the notes of a folder),
/// then keeps the items the expression accepts. Templates and the query's
/// own note are never listed; the trash is outside the tables it reads.
class QueryEngine {
  QueryEngine(this.db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DatabaseExecutor db;
  final DateTime Function() _now;

  /// Runs [query]; [ownNoteId] is the note the query block is in.
  Future<QueryResult> run(ParsedQuery query, {String? ownNoteId}) async {
    final now = _now();
    final run = _Run(this, query, now);
    final templates = await _templates();
    await run.prepare(query.filter);

    var items = switch (query.kind) {
      QueryKind.notes => await _notes(),
      QueryKind.tasks => await _tasks(),
      QueryKind.blocks => await _blocks(run.seedBlocks()),
    };
    items = [
      for (final item in items)
        if (item.noteId != ownNoteId && !templates.contains(item.noteId)) item,
    ];
    if (query.kind == QueryKind.notes && run.usesModified) {
      await _noteChanges(items, all: true);
    }
    final kept = [
      for (final item in items)
        if (run.matches(query.filter, item)) item,
    ];
    if (query.kind == QueryKind.notes && !run.usesModified) {
      await _noteChanges(kept, all: false);
    }

    final sort =
        query.sort.isNotEmpty
            ? query.sort
            : switch (query.kind) {
              QueryKind.notes => const [
                SortKey(SortField.modified, descending: true),
              ],
              QueryKind.tasks => const [
                SortKey(SortField.due, descending: false),
              ],
              QueryKind.blocks => const [
                SortKey(SortField.title, descending: false),
              ],
            };
    kept.sort((a, b) => _compare(a, b, sort, query.kind));

    final limit = query.limit;
    final shown = limit == null ? kept : kept.take(limit);
    final folders = query.kind == QueryKind.notes ? await _folders() : null;
    return QueryResult(query.kind, [
      for (final item in shown) _hit(item, query.kind, folders),
    ], kept.length);
  }

  QueryHit _hit(_Item item, QueryKind kind, Map<String, _Folder>? folders) =>
      switch (kind) {
        QueryKind.notes => NoteHit(
          noteId: item.noteId,
          noteTitle: item.noteTitle,
          folderTitle: folders![item.folderId]?.title,
          created: item.created,
          modified: item.modified,
        ),
        QueryKind.tasks => TaskHit(
          noteId: item.noteId,
          noteTitle: item.noteTitle,
          blockId: item.id,
          text: item.text,
          done: item.done,
          due: item.due,
        ),
        QueryKind.blocks => BlockHit(
          noteId: item.noteId,
          noteTitle: item.noteTitle,
          blockId: item.id,
          text: item.text,
          type: item.type,
        ),
      };

  static int _compare(_Item a, _Item b, List<SortKey> keys, QueryKind kind) {
    if (kind == QueryKind.tasks && a.done != b.done) return a.done ? 1 : -1;
    for (final key in keys) {
      var c = switch (key.field) {
        SortField.title => _byTitle(a, b),
        SortField.created => a.created.compareTo(b.created),
        SortField.modified => a.modified.compareTo(b.modified),
        SortField.due => _byDue(a, b, key.descending),
      };
      if (key.descending && key.field != SortField.due) c = -c;
      if (c != 0) return c;
    }
    final c = _byTitle(a, b);
    return c != 0 ? c : a.order.compareTo(b.order);
  }

  static int _byTitle(_Item a, _Item b) =>
      a.noteTitle.toLowerCase().compareTo(b.noteTitle.toLowerCase());

  /// Items without a date come last either way.
  static int _byDue(_Item a, _Item b, bool descending) {
    final da = a.due?.dueAt, dbb = b.due?.dueAt;
    if (da == null || dbb == null) {
      return da == null ? (dbb == null ? 0 : 1) : -1;
    }
    return descending ? dbb.compareTo(da) : da.compareTo(dbb);
  }

  // ---------------------------------------------------------------------------
  // Items
  // ---------------------------------------------------------------------------

  Future<Set<String>> _templates() async {
    final rows = await db.rawQuery(
      'WITH RECURSIVE ${TemplateService.templateTreeSql} '
      'SELECT id FROM template_tree',
    );
    return {for (final r in rows) r['id'] as String};
  }

  Future<List<_Item>> _notes() async {
    final rows = await db.rawQuery('''
      SELECT n.id AS id, n.parent_id AS folder_id, n.created_at AS created,
             MAX(n.updated_at, COALESCE(bc.updated_at, 0)) AS changed,
             bc.content AS title, n."order" AS ord
      FROM block n LEFT JOIN block_content bc ON bc.block_id = n.id
      WHERE n.type = 'note'
    ''');
    return [
      for (final r in rows)
        _Item(
          id: r['id'] as String,
          noteId: r['id'] as String,
          noteTitle: ((r['title'] as String?) ?? '').trim(),
          folderId: r['folder_id'] as String?,
          created: _time(r['created']),
          modified: _time(r['changed']),
          order: (r['ord'] as num).toDouble(),
          type: BlockType.note,
        ),
    ];
  }

  /// Sets the [_Item.modified] of [notes]: the last change of the note or of
  /// any of its blocks. [all]: every note of the workspace is in [notes].
  Future<void> _noteChanges(List<_Item> notes, {required bool all}) async {
    if (notes.isEmpty) return;
    final changed = <String, int>{};
    Future<void> read(String? marks, List<Object?> args) async {
      final rows = await db.rawQuery('''
        WITH RECURSIVE ${NoteTreeSql.blocksOfNotes(marks)}
        SELECT bn.note_id AS note_id,
               MAX(MAX(b.updated_at, COALESCE(bc.updated_at, 0))) AS changed
        FROM block_note bn
        CROSS JOIN block b ON b.id = bn.block_id
        LEFT JOIN block_content bc ON bc.block_id = b.id
        GROUP BY bn.note_id
      ''', args);
      for (final r in rows) {
        changed[r['note_id'] as String] = (r['changed'] as num).toInt();
      }
    }

    if (all) {
      await read(null, const []);
    } else {
      const chunk = BlockContentDatabase.maxParameters;
      for (var i = 0; i < notes.length; i += chunk) {
        final part = [for (final n in notes.skip(i).take(chunk)) n.noteId];
        await read(List.filled(part.length, '?').join(','), part);
      }
    }
    for (final n in notes) {
      final at = changed[n.noteId];
      if (at != null && at > n.modified.millisecondsSinceEpoch) {
        n.modified = DateTime.fromMillisecondsSinceEpoch(at);
      }
    }
  }

  static const _itemColumns = '''
    b.id AS id, b.type AS type, b."order" AS ord, b.created_at AS created,
    MAX(b.updated_at, COALESCE(bc.updated_at, 0)) AS changed,
    bc.content AS text, bn.note_id AS note_id, nbc.content AS note_title,
    n.parent_id AS folder_id''';

  static const _itemJoins = '''
    FROM block_note bn
    CROSS JOIN block b ON b.id = bn.block_id
    JOIN block_content bc ON bc.block_id = b.id
    JOIN block n ON n.id = bn.note_id
    LEFT JOIN block_content nbc ON nbc.block_id = bn.note_id''';

  Future<List<_Item>> _tasks() async {
    final rows = await db.rawQuery('''
      WITH RECURSIVE
      ${NoteTreeSql.blockNoteWhere("b.type IN ('todoItem', 'todoDone')")}
      SELECT $_itemColumns
      $_itemJoins
    ''');
    return rows.map(_item).toList();
  }

  /// The blocks among [ids], without the titles of their notes and the
  /// query blocks (whose text is a query, not content).
  Future<List<_Item>> _blocks(Set<String> ids) async {
    final items = <_Item>[];
    final list = ids.toList();
    const chunk = BlockContentDatabase.maxParameters;
    for (var i = 0; i < list.length; i += chunk) {
      final part = list.sublist(i, (i + chunk).clamp(0, list.length));
      final rows = await db.rawQuery('''
        WITH RECURSIVE
        ${NoteTreeSql.blockNote(List.filled(part.length, '?').join(','))}
        SELECT $_itemColumns
        $_itemJoins
        WHERE b.type != 'query' AND NOT ${NoteTreeSql.isTitle('b')}
      ''', part);
      items.addAll(rows.map(_item));
    }
    return items;
  }

  static _Item _item(Map<String, Object?> r) {
    final type = BlockType.values.asNameMap()[r['type']] ?? BlockType.paragraph;
    final text = (r['text'] as String?) ?? '';
    return _Item(
      id: r['id'] as String,
      noteId: r['note_id'] as String,
      noteTitle: ((r['note_title'] as String?) ?? '').trim(),
      folderId: r['folder_id'] as String?,
      created: _time(r['created']),
      modified: _time(r['changed']),
      order: (r['ord'] as num).toDouble(),
      type: type,
      text: text,
      done: type == BlockType.todoDone,
      due:
          type == BlockType.todoItem || type == BlockType.todoDone
              ? TaskDue.parse(text)
              : null,
    );
  }

  static DateTime _time(Object? millis) =>
      DateTime.fromMillisecondsSinceEpoch((millis as num?)?.toInt() ?? 0);

  // ---------------------------------------------------------------------------
  // What the terms need
  // ---------------------------------------------------------------------------

  Future<Map<String, _Folder>> _folders() async {
    final rows = await db.rawQuery('''
      SELECT b.id AS id, b.parent_id AS parent_id, bc.content AS title
      FROM block b LEFT JOIN block_content bc ON bc.block_id = b.id
      WHERE b.type = 'folder'
    ''');
    return {
      for (final r in rows)
        r['id'] as String: _Folder(
          ((r['title'] as String?) ?? '').trim(),
          r['parent_id'] as String?,
        ),
    };
  }

  /// The full-text expression of a word (a prefix, as in the search bar) or
  /// of a phrase; null when nothing searchable is left.
  static String? ftsOf(String text, {required bool phrase}) {
    final words = [
      for (final w in text.split(RegExp(r'\s+')))
        if (w.replaceAll(RegExp(r'[^\wÀ-ɏ]'), '') case final s
            when s.isNotEmpty)
          s,
    ];
    if (words.isEmpty) return null;
    if (!phrase || words.length == 1) {
      return words.map((w) => '$w*').join(' ');
    }
    return '"${words.join(' ')}"';
  }

  /// The blocks whose text matches [fts].
  Future<Set<String>> _ftsBlocks(String fts) async {
    try {
      final rows = await db.rawQuery(
        'SELECT block_id FROM block_content_fts WHERE block_content_fts MATCH ?',
        [fts],
      );
      return {for (final r in rows) r['block_id'] as String};
    } on DatabaseException {
      return {};
    }
  }

  /// The notes holding a block that matches [fts], or whose title does.
  Future<Set<String>> _ftsNotes(String fts) async {
    try {
      final rows = await db.rawQuery(
        '''
        WITH RECURSIVE hits(id) AS (
          SELECT block_id FROM block_content_fts
          WHERE block_content_fts MATCH ?
        ),
        ${NoteTreeSql.blockNote('SELECT id FROM hits')}
        SELECT note_id AS id FROM block_note
        UNION
        SELECT h.id FROM hits h CROSS JOIN block b ON b.id = h.id
        WHERE b.type = 'note'
        ''',
        [fts],
      );
      return {for (final r in rows) r['id'] as String};
    } on DatabaseException {
      return {};
    }
  }

  static String _escapeLike(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');

  /// The blocks that carry [tag] (or a nested tag), and the blocks nested
  /// under them: a tag on a block holds for what is under it, and a tag on
  /// a note's title for the whole note.
  Future<Set<String>> tagBlocks(String tag) async {
    final like = '${_escapeLike(tag)}/%';
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE tagged(id, depth) AS (
        SELECT block_id, 0 FROM block_tags
        WHERE tag = ? OR tag LIKE ? ESCAPE '\\'
        UNION
        SELECT b.parent_id, 0 FROM block_tags t
        CROSS JOIN block b ON b.id = t.block_id
        WHERE (t.tag = ? OR t.tag LIKE ? ESCAPE '\\')
          AND ${NoteTreeSql.isTitle('b')}
        UNION
        SELECT b.id, t.depth + 1 FROM tagged t
        CROSS JOIN block b ON b.parent_id = t.id
        WHERE t.depth < ${NoteTreeSql.maxDepth}
          AND b.type NOT IN ('note', 'folder')
      )
      SELECT DISTINCT id FROM tagged
      ''',
      [tag, like, tag, like],
    );
    return {for (final r in rows) r['id'] as String};
  }

  /// The notes whose property [key] (any case) passes [test]. The keys the
  /// app sets itself are not the user's (FR-2.9).
  Future<Set<String>> _propertyNotes(String key, ValueTest test) async {
    if (BlockPropertyDatabase.internalKeys.contains(key.toLowerCase())) {
      return {};
    }
    final rows = await db.rawQuery(
      'SELECT block_id, value FROM block_property WHERE key = ? COLLATE NOCASE',
      [key],
    );
    return {
      for (final r in rows)
        if (test.matches((r['value'] as String?) ?? ''))
          r['block_id'] as String,
    };
  }
}

class _Folder {
  const _Folder(this.title, this.parentId);
  final String title;
  final String? parentId;
}

class _Item {
  _Item({
    required this.id,
    required this.noteId,
    required this.noteTitle,
    required this.folderId,
    required this.created,
    required this.modified,
    required this.order,
    required this.type,
    this.text = '',
    this.done = false,
    this.due,
  });

  /// The note's id for a note, the block's for a task or a block.
  final String id;
  final String noteId;
  final String noteTitle;

  /// The folder of the note, null at the root.
  final String? folderId;
  final DateTime created;
  DateTime modified;
  final double order;
  final BlockType type;
  final String text;
  final bool done;
  final TaskDue? due;
}

/// What the terms of one query found, read once before the items are
/// tested.
class _Run {
  _Run(this.engine, this.query, this.now);

  final QueryEngine engine;
  final ParsedQuery query;
  final DateTime now;

  bool get _byNote => query.kind == QueryKind.notes;

  final _text = <String, Set<String>?>{};
  final _tags = <String, Set<String>>{};
  final _properties = <PropertyTerm, Set<String>>{};
  final _folders = <String, Set<String>>{};
  var usesModified = false;

  String _textKey(QueryExpr e) => switch (e) {
    WordTerm(:final word) => 'w:$word',
    PhraseTerm(:final phrase) => 'p:$phrase',
    _ => '',
  };

  Future<void> prepare(QueryExpr e) async {
    switch (e) {
      case AllOf(:final parts) || AnyOf(:final parts):
        for (final part in parts) {
          await prepare(part);
        }
      case NoneOf(:final part):
        await prepare(part);
      case WordTerm(:final word):
        await _prepareText(_textKey(e), word, phrase: false);
      case PhraseTerm(:final phrase):
        await _prepareText(_textKey(e), phrase, phrase: true);
      case TagTerm(:final tag):
        if (_tags.containsKey(tag)) return;
        _tags[tag] =
            _byNote
                ? await TagDatabase.noteIdsForTags(engine.db, [tag])
                : await engine.tagBlocks(tag);
      case PropertyTerm(:final key, :final test):
        _properties[e] = await engine._propertyNotes(key, test);
      case InTerm(:final folder):
        _folders[folder] ??= await _folderTree(folder);
      case DateTerm(:final field):
        if (field == DateField.modified) usesModified = true;
      case Everything() ||
          InRootTerm() ||
          DueTerm() ||
          DueWordTerm() ||
          StateTerm():
        break;
    }
  }

  Future<void> _prepareText(
    String key,
    String text, {
    required bool phrase,
  }) async {
    if (_text.containsKey(key)) return;
    final fts = QueryEngine.ftsOf(text, phrase: phrase);
    _text[key] =
        fts == null
            ? null
            : _byNote
            ? await engine._ftsNotes(fts)
            : await engine._ftsBlocks(fts);
  }

  /// The folders named [name] (any case) and every folder inside them.
  Future<Set<String>> _folderTree(String name) async {
    final folders = await engine._folders();
    final wanted = name.toLowerCase();
    final result = <String>{};
    for (final id in folders.keys) {
      String? at = id;
      var steps = 0;
      while (at != null && steps++ < 256) {
        final folder = folders[at];
        if (folder == null) break;
        if (folder.title.toLowerCase() == wanted) {
          result.add(id);
          break;
        }
        at = folder.parentId;
      }
    }
    return result;
  }

  /// For a query of blocks: the blocks its words, phrases and tags found.
  /// Every block it can list is among them (the syntax makes sure of it).
  Set<String> seedBlocks() => {
    for (final ids in _text.values) ...?ids,
    for (final ids in _tags.values) ...ids,
  };

  bool matches(QueryExpr e, _Item item) {
    switch (e) {
      case AllOf(:final parts):
        return parts.every((p) => matches(p, item));
      case AnyOf(:final parts):
        return parts.any((p) => matches(p, item));
      case NoneOf(:final part):
        return !matches(part, item);
      case Everything():
        return true;
      case WordTerm() || PhraseTerm():
        final ids = _text[_textKey(e)];
        if (ids == null) return true; // nothing searchable in it
        return ids.contains(_byNote ? item.noteId : item.id);
      case TagTerm(:final tag):
        return _tags[tag]!.contains(_byNote ? item.noteId : item.id);
      case PropertyTerm():
        return _properties[e]!.contains(item.noteId);
      case InRootTerm():
        return item.folderId == null;
      case InTerm(:final folder):
        return item.folderId != null &&
            _folders[folder]!.contains(item.folderId);
      case DateTerm(:final field, :final test):
        final at = field == DateField.created ? item.created : item.modified;
        return test.matches(QueryDay.of(at), now: now);
      case DueTerm(:final test):
        final due = item.due;
        return due != null && test.matches(QueryDay.of(due.date), now: now);
      case DueWordTerm(:final word):
        final due = item.due;
        if (word == DueWord.none) return due == null;
        if (due == null) return false;
        final day = QueryDay.of(due.date);
        final today = QueryDay.of(now);
        return switch (word) {
          DueWord.today => day == today,
          DueWord.week =>
            day.compareTo(today) >= 0 && day.compareTo(today.plusDays(6)) <= 0,
          DueWord.overdue => !item.done && due.isOverdue(now),
          DueWord.none => false,
        };
      case StateTerm(:final done):
        return item.done == done;
    }
  }
}
