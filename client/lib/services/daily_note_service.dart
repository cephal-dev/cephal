import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';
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

  SharedPreferences? _prefs;

  /// The day as stored in the property: 2026-11-24.
  static String dayKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  Future<DailyTitleFormat> format() async {
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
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

  /// Used for the notes of the days to come; a note already made keeps its
  /// title.
  Future<void> setFormat(DailyTitleFormat format) async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setString(_formatKey, format.name);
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
      final rows = await txn.rawQuery(
        '''
        SELECT b.id AS id FROM block_property p
        JOIN block b ON b.id = p.block_id
        WHERE p.key = ? AND p.value = ? AND b.type = 'note'
        ORDER BY b.created_at ASC LIMIT 1
      ''',
        [BlockPropertyDatabase.keyDaily, key],
      );
      if (rows.isNotEmpty) return rows.first['id'] as String;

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
}
