import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/utils/block_parser.dart';

/// Voice notes (FR-9.7): a note that keeps the recording and its transcript.
class VoiceNoteService {
  /// Makes a note in [parentId] (the Inbox by default) titled [title] (made
  /// unique), holding an audio block for the WAV at [wavPath], copied into
  /// the attachments, then [paragraphs], the transcript, as text blocks
  /// nested under the audio block (derived text design §1); without a
  /// transcript, one empty paragraph after it, to write in. Returns the
  /// note id.
  static Future<String> create({
    required String wavPath,
    required String title,
    required List<String> paragraphs,
    String? parentId,
  }) async {
    final capture = CaptureService();
    final db = await BlockDatabase.instance.database;
    final parent = parentId ?? await capture.ensureInbox();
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
      if (paragraphs.isEmpty)
        (
          BlockFactory.create(
            type: BlockType.paragraph,
            parent: note.id,
            order: 2,
          ),
          '',
        ),
      for (var i = 0; i < paragraphs.length; i++)
        (
          BlockFactory.create(
            type: BlockType.paragraph,
            parent: audio.id,
            order: i.toDouble(),
          ),
          paragraphs[i],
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
      await TagDatabase.syncTags(txn, {
        for (final (block, content) in children.skip(2))
          block.id: BlockParser.extractTags(content),
      });
    });
    return note.id;
  }
}
