import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/services/template_service.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// How the title of a daily note is written (FR-4.11).
enum DailyTitleFormat {
  /// 2026-11-24
  iso,

  /// 24/11/2026
  dayMonthYear,

  /// Tuesday, November 24, 2026 (in the language of the app)
  long;

  String title(DateTime day, String locale) => switch (this) {
    DailyTitleFormat.iso => DailyNoteService.dayKey(day),
    DailyTitleFormat.dayMonthYear => DateFormat('dd/MM/yyyy').format(day),
    DailyTitleFormat.long => _long(day, locale),
  };

  static String _long(DateTime day, String locale) {
    try {
      final text = DateFormat.yMMMMEEEEd(locale).format(day);
      // French writes the day in lower case: a title starts with a capital.
      return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
    } catch (_) {
      // The date names of this language are not loaded.
      return DailyNoteService.dayKey(day);
    }
  }
}

/// The note of the day (FR-4.11): one per day, in a `Journal` folder created on
/// first use. The day is kept in the note's `daily` property, so renaming or
/// moving the note never makes a second one for the same day.
class DailyNoteService {
  DailyNoteService._();
  static final DailyNoteService instance = DailyNoteService._();

  static const journalName = 'Journal';
  static const _formatKey = 'daily_note_format';

  /// The day as stored in the property: 2026-11-24.
  static String dayKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  Future<DailyTitleFormat> format() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString(_formatKey);
      return DailyTitleFormat.values.firstWhere(
        (f) => f.name == name,
        orElse: () => DailyTitleFormat.iso,
      );
    } catch (e) {
      debugPrint('Reading the daily note format failed: $e');
      return DailyTitleFormat.iso;
    }
  }

  /// Used for the notes of the days to come; [retitle] gives it to those
  /// already made.
  Future<void> setFormat(DailyTitleFormat format) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_formatKey, format.name);
  }

  /// The languages a title may have been written in.
  static const _locales = ['en', 'fr'];

  /// [title], of the note of [day], with its date written in [format]; null
  /// when it does not start with that date in one of the formats: the user
  /// gave the note a title of their own. What follows the date stays, but
  /// the `(2)` of a title that was taken.
  @visibleForTesting
  static String? retitled(
    String title,
    DateTime day,
    DailyTitleFormat format,
    String locale,
  ) {
    final trimmed = title.trim();
    for (final old in DailyTitleFormat.values) {
      for (final language in _locales) {
        final date = old.title(day, language);
        if (!trimmed.toLowerCase().startsWith(date.toLowerCase())) continue;
        final rest = trimmed.substring(date.length);
        // "2026-11-241" is not a date.
        if (rest.startsWith(RegExp(r'[\p{L}\p{N}]', unicode: true))) continue;
        final own = RegExp(r'^ \(\d+\)$').hasMatch(rest) ? '' : rest;
        return '${format.title(day, locale)}$own';
      }
    }
    return null;
  }

  /// Writes the date of every daily note already made in [format], in their
  /// titles and in the links to them (FR-4.11). A title of the user's own
  /// stays. Returns how many notes were renamed.
  Future<int> retitle(DailyTitleFormat format, {String locale = 'en'}) async {
    // What is being written must be in the database, and not come back over
    // the new titles.
    await OpenEditors.saveAll();
    final db = await BlockDatabase.instance.database;
    final changed = <String>{};
    var count = 0;
    await db.transaction((txn) async {
      final renamed = <String, String>{};
      for (final row in await txn.rawQuery(
        '''
        SELECT b.id, p.value AS day, c.content AS title
        FROM block_property p
        JOIN block b ON b.id = p.block_id AND b.type = 'note'
        JOIN block_content c ON c.block_id = b.id
        WHERE p.key = ? ORDER BY p.value, b.created_at
        ''',
        [BlockPropertyDatabase.keyDaily],
      )) {
        final day = DateTime.tryParse(row['day'] as String? ?? '');
        final before = row['title'] as String? ?? '';
        if (day == null) continue;
        final wanted = retitled(before, day, format, locale);
        if (wanted == null || wanted == before.trim()) continue;
        final id = row['id'] as String;
        final title = await NoteTitles.uniqueTitle(txn, wanted, excludeId: id);
        if (title == before.trim()) continue;
        await NoteTitles.setTitle(txn, id, before, title);
        renamed[before.trim()] = title;
        changed.add(id);
        count++;
      }
      if (renamed.isEmpty) return;
      for (final block in await LinkDatabase.rewriteLinkTexts(txn, renamed)) {
        final note = await BlockDatabase.noteIdOf(txn, block);
        if (note != null) changed.add(note);
      }
    });
    // A day opened and still empty (#219), like today's in its tab.
    for (final draft in List.of(_drafts.values)) {
      final title = await NoteTitles.uniqueTitle(
        db,
        format.title(DateTime.parse(draft.key), locale),
        excludeId: draft.noteId,
      );
      if (title == draft.title || !_drafts.containsKey(draft.noteId)) continue;
      _drafts[draft.noteId] = DailyDraft._(
        draft.noteId,
        draft.key,
        title,
        draft.journalId,
      );
      changed.add(draft.noteId);
    }
    if (changed.isNotEmpty) {
      RefactoringEvents.emit(NotesRefactored(changed: changed));
    }
    return count;
  }

  /// The id of the Journal folder, created at the root if there is none. It is
  /// found by a property, so it can be renamed or moved.
  Future<String> ensureJournal(Transaction db) async {
    final existing = await BlockPropertyDatabase.findBlockWith(
      db,
      BlockPropertyDatabase.keySystem,
      'journal',
    );
    if (existing != null) return existing;

    final rows = await db.rawQuery(
      'SELECT MAX("order") AS m FROM block WHERE parent_id IS NULL',
    );
    final folder = BlockFactory.create(
      type: BlockType.folder,
      id: await BlockDatabase.freeId(db, IdFactory.system('journal')),
      order: ((rows.first['m'] as num?)?.toDouble() ?? 0) + 1,
    );
    await BlockDatabase.instance.insertBlock(folder, txn: db);
    await BlockContentDatabase.instance.insertBlockContent(
      BlockContentFactory.create(blockId: folder.id, content: journalName),
      folder,
      txn: db,
    );
    await BlockPropertyDatabase.setValue(
      db,
      folder.id,
      BlockPropertyDatabase.keySystem,
      'journal',
    );
    return folder.id;
  }

  /// The id of the note of [now]'s day, made if it does not exist yet: titled
  /// with the date (a title taken by another note gets `(2)`), filled from the
  /// daily template when one is chosen, else one empty paragraph.
  Future<String> today({DateTime? now, String locale = 'en'}) async {
    final day = now ?? DateTime.now();
    final key = dayKey(day);
    final format = await this.format();
    final db = await BlockDatabase.instance.database;
    // Read before the transaction: a query outside it would wait for it.
    final template = await TemplateService.instance.dailyTemplate();

    return db.transaction((txn) async {
      final existing = await _existing(txn, key);
      if (existing != null) return existing;

      final journal = await ensureJournal(txn);
      final title = await NoteTitles.uniqueTitle(
        txn,
        format.title(day, locale),
      );
      final last = await txn.rawQuery(
        'SELECT MAX("order") AS m FROM block WHERE parent_id = ?',
        [journal],
      );
      // Fixed ids from the day (sync design §5.6): two devices that make the
      // note of the same day make the same blocks.
      final noteId = await BlockDatabase.freeId(
        txn,
        IdFactory.named('daily:$key'),
      );
      String idOf(String part) => IdFactory.named('daily:$noteId:$part');
      final note = BlockFactory.create(
        id: noteId,
        type: BlockType.note,
        parent: journal,
        order: ((last.first['m'] as num?)?.toDouble() ?? 0) + 1,
      );
      final heading = BlockFactory.create(
        id: idOf('title'),
        type: BlockType.heading1,
        parent: note.id,
        order: 0,
      );
      await BlockDatabase.instance.insertBlock(note, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: note.id, content: title),
        note,
        txn: txn,
      );
      await BlockDatabase.instance.insertBlock(heading, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: heading.id, content: title),
        heading,
        txn: txn,
      );
      // The template's blocks, or one empty paragraph (FR-6.7).
      if (template != null) {
        await TemplateService.instance.applyIn(
          txn,
          templateId: template,
          noteId: note.id,
          now: day,
          title: title,
          idOf: (i) => idOf('$i'),
        );
      } else {
        final paragraph = BlockFactory.create(
          id: idOf('1'),
          type: BlockType.paragraph,
          parent: note.id,
          order: 1,
        );
        await BlockDatabase.instance.insertBlock(paragraph, txn: txn);
        await BlockContentDatabase.instance.insertBlockContent(
          BlockContentFactory.create(blockId: paragraph.id, content: ''),
          paragraph,
          txn: txn,
        );
      }
      await BlockPropertyDatabase.setValue(
        txn,
        note.id,
        BlockPropertyDatabase.keyDaily,
        key,
      );
      return note.id;
    });
  }

  /// The note of the day [key] (2026-11-24), the oldest if there are several.
  static Future<String?> _existing(DatabaseExecutor db, String key) async {
    final rows = await db.rawQuery(
      '''
      SELECT b.id AS id FROM block_property p
      JOIN block b ON b.id = p.block_id
      WHERE p.key = ? AND p.value = ? AND b.type = 'note'
      ORDER BY b.created_at ASC LIMIT 1
    ''',
      [BlockPropertyDatabase.keyDaily, key],
    );
    return rows.isEmpty ? null : rows.first['id'] as String;
  }

  // ---------------------------------------------------------------------------
  // A daily note not written yet (#219)
  // ---------------------------------------------------------------------------

  final _drafts = <String, DailyDraft>{};

  /// The id of the note of [now]'s day, to open it. A day that has none gets
  /// a draft: the note lives in memory only ([draftNode]) until the editor's
  /// first save finds something written in it ([DailyDraft.worthKeeping])
  /// and writes it ([place], [markDay]), so a daily note opened and left empty is not
  /// kept. With a daily template the note is made at once, as by [today]:
  /// it holds the template's text.
  Future<String> open({DateTime? now, String locale = 'en'}) async {
    final day = now ?? DateTime.now();
    final key = dayKey(day);
    final db = await BlockDatabase.instance.database;
    final existing = await _existing(db, key);
    if (existing != null) return existing;
    if (await TemplateService.instance.dailyTemplate() != null) {
      return today(now: day, locale: locale);
    }
    final format = await this.format();
    final title = await NoteTitles.uniqueTitle(db, format.title(day, locale));
    // The ids [today] would give it (sync design §5.6).
    final noteId = await BlockDatabase.freeId(
      db,
      IdFactory.named('daily:$key'),
    );
    final journal = await BlockPropertyDatabase.findBlockWith(
      db,
      BlockPropertyDatabase.keySystem,
      'journal',
    );
    _drafts[noteId] = DailyDraft._(noteId, key, title, journal);
    return noteId;
  }

  /// The draft of the note [noteId], null when it is not a draft (or no
  /// longer: it was saved).
  DailyDraft? draftOf(String noteId) => _drafts[noteId];

  /// The note [noteId] as a draft not saved yet, with its blocks; null when
  /// it is not a draft or is in the database now (saved, or received from
  /// another device).
  Future<BlockNode?> draftNode(String noteId) async {
    final draft = _drafts[noteId];
    if (draft == null) return null;
    if (await BlockDatabase.instance.getBlockById(noteId) != null) {
      _drafts.remove(noteId);
      return null;
    }
    return draft.node();
  }

  /// In the transaction of the draft's first save, before [note] is written:
  /// the Journal folder and the note's place at its end.
  Future<void> place(Transaction txn, BlockNode note) async {
    final journal = await ensureJournal(txn);
    final last = await txn.rawQuery(
      'SELECT MAX("order") AS m FROM block WHERE parent_id = ?',
      [journal],
    );
    note.parentId = journal;
    note.order = ((last.first['m'] as num?)?.toDouble() ?? 0) + 1;
  }

  /// In the same transaction, once the note block is written: its day.
  Future<void> markDay(Transaction txn, DailyDraft draft) async {
    await BlockPropertyDatabase.setValue(
      txn,
      draft.noteId,
      BlockPropertyDatabase.keyDaily,
      draft.key,
    );
  }

  /// The draft [noteId] was saved: the note is in the database now.
  void saved(String noteId) => _drafts.remove(noteId);

  /// Forgets every draft. For tests.
  @visibleForTesting
  void clearDrafts() => _drafts.clear();
}

/// The note of a day that has none yet (#219): what [DailyNoteService.today]
/// would make, kept in memory until something is written in it.
class DailyDraft {
  DailyDraft._(this.noteId, this.key, this.title, this.journalId);

  final String noteId;

  /// The day, as the `daily` property holds it: 2026-11-24.
  final String key;

  /// The title it was given.
  final String title;

  /// The Journal folder when there is one already; made by the first save.
  final String? journalId;

  /// A new copy of the note's blocks: its title and one empty paragraph,
  /// with the ids [DailyNoteService.today] gives them.
  BlockNode node() {
    String idOf(String part) => IdFactory.named('daily:$noteId:$part');
    BlockNode nodeOf(
      String id,
      BlockType type,
      String? parent,
      double order,
      String content,
    ) {
      final block = BlockFactory.create(
        id: id,
        type: type,
        parent: parent,
        order: order,
      );
      return BlockNode.fromBlockAndContent(
        block,
        BlockContentFactory.create(blockId: id, content: content),
      );
    }

    final note = nodeOf(noteId, BlockType.note, journalId, 0, title);
    note.children = [
      nodeOf(idOf('title'), BlockType.heading1, noteId, 0, title),
      nodeOf(idOf('1'), BlockType.paragraph, noteId, 1, ''),
    ];
    return note;
  }

  /// Whether [note] (this draft, being edited) holds more than it was given:
  /// a block with text, or a title of its own.
  bool worthKeeping(BlockNode note) {
    final children = note.children ?? const <BlockNode>[];
    if (children.isEmpty) return false;
    final heading = (children.first.blockContent.content ?? '').trim();
    if (heading.isNotEmpty && heading != title) return true;
    return children
        .skip(1)
        .any((c) => (c.blockContent.content ?? '').trim().isNotEmpty);
  }
}
