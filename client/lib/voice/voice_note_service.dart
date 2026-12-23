import 'package:Cephal/models/block.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/utils/block_parser.dart';

/// Voice notes (FR-9.7): a note that keeps the recording and its transcript.
class VoiceNoteService {
  /// The block types a dictation writes into and nests its recording under.
  static const dictationHosts = {
    BlockType.paragraph,
    BlockType.heading1,
    BlockType.heading2,
    BlockType.heading3,
    BlockType.listItem,
    BlockType.numberedItem,
    BlockType.quote,
    BlockType.todoItem,
    BlockType.todoDone,
  };

  /// Makes a note in [parentId] (when null, the Inbox, or the root without
  /// [inbox]) titled [title] (made
  /// unique), holding an audio block for the WAV at [wavPath], copied into
  /// the attachments, and one empty paragraph after it, to write in. The
  /// text comes later ([TranscriptionQueue]).
  static Future<({String noteId, String audioId})> create({
    required String wavPath,
    required String title,
    String? parentId,
    bool inbox = true,
  }) async {
    final capture = CaptureService();
    final db = await BlockDatabase.instance.database;
    final parent =
        parentId ?? (inbox ? await capture.ensureInbox() : null);
    final unique = await NoteTitles.uniqueTitle(db, title);
    final reference = await AttachmentStore.instance.import(wavPath);
    final note = BlockFactory.create(
      type: BlockType.note,
      parent: parent,
      order: await capture.nextOrder(parent),
    );
    final audio = BlockFactory.create(
      type: BlockType.audio,
      parent: note.id,
      order: 1,
    );
    final children = <(Block, String)>[
      (
        BlockFactory.create(
          type: BlockType.heading1,
          parent: note.id,
          order: 0,
        ),
        unique,
      ),
      (audio, reference),
      (
        BlockFactory.create(
          type: BlockType.paragraph,
          parent: note.id,
          order: 2,
        ),
        '',
      ),
    ];

    await db.transaction((txn) async {
      await BlockDatabase.instance.insertBlock(note, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: note.id, content: unique),
        note,
        txn: txn,
      );
      for (final (block, content) in children) {
        await BlockDatabase.instance.insertBlock(block, txn: txn);
        await BlockContentDatabase.instance.insertBlockContent(
          BlockContentFactory.create(blockId: block.id, content: content),
          block,
          txn: txn,
        );
      }
    });
    return (noteId: note.id, audioId: audio.id);
  }

  /// The file of the recording [audioId]; null when the block is gone.
  static Future<String?> referenceOf(String audioId) async {
    final db = await BlockDatabase.instance.database;
    final rows = await db.rawQuery(
      'SELECT c.content FROM block b JOIN block_content c '
      'ON c.block_id = b.id WHERE b.id = ? AND b.type = ?',
      [audioId, BlockType.audio.name],
    );
    return rows.firstOrNull?['content'] as String?;
  }

  /// Writes [paragraphs], the text of the recording [audioId], in the
  /// database, one block each nested under it (derived text design §1), or
  /// into the empty block it was dictated in. The note is not open: one that
  /// is takes the text itself (`OpenEditor.addTranscript`). Nothing happens
  /// when the recording is gone or has its text already.
  static Future<void> addTranscript(
    String audioId,
    List<String> paragraphs,
  ) async {
    final db = await BlockDatabase.instance.database;
    final added = await db.transaction((txn) async {
      final rows = await txn.rawQuery(
        'SELECT p.id AS host, p.type AS host_type, c.content AS host_text, '
        '(SELECT COUNT(*) FROM block x WHERE x.parent_id = b.id) AS nested '
        'FROM block b LEFT JOIN block p ON p.id = b.parent_id '
        'LEFT JOIN block_content c ON c.block_id = p.id '
        'WHERE b.id = ? AND b.type = ?',
        [audioId, BlockType.audio.name],
      );
      if (rows.isEmpty || (rows.first['nested'] as int) > 0) return false;
      final host = rows.first;
      final hostText = host['host_text'] as String? ?? '';
      if (dictationHosts.any((t) => t.name == host['host_type']) &&
          hostText.trim().isEmpty) {
        final id = host['host'] as String;
        final text = paragraphs.join(' ');
        final contents = BlockContentDatabase.instance;
        final content = await contents.selectBlockContent(id, txn: txn);
        content
          ..content = text
          ..updatedAt = DateTime.now();
        final rows = await txn.query('block', where: 'id = ?', whereArgs: [id]);
        await contents.updateBlockContent(
          content,
          Block.fromRow(rows.first),
          txn: txn,
        );
        await TagDatabase.syncTags(txn, {id: BlockParser.extractTags(text)});
        return true;
      }
      final tags = <String, List<String>>{};
      for (var i = 0; i < paragraphs.length; i++) {
        final block = BlockFactory.create(
          type: BlockType.paragraph,
          parent: audioId,
          order: i.toDouble(),
        );
        await BlockDatabase.instance.insertBlock(block, txn: txn);
        await BlockContentDatabase.instance.insertBlockContent(
          BlockContentFactory.create(blockId: block.id, content: paragraphs[i]),
          block,
          txn: txn,
        );
        tags[block.id] = BlockParser.extractTags(paragraphs[i]);
      }
      await TagDatabase.syncTags(txn, tags);
      return true;
    });
    if (!added) return;
    final noteId = await BlockDatabase.noteIdOf(db, audioId);
    if (noteId == null) return;
    // Lists and searches that show the note read it again.
    SyncEvents.emit(RemoteChanges(changed: {noteId}));
    SemanticIndex.instance.requestUpdate(noteId: noteId);
  }
}
