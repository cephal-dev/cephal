import 'package:client/models/note.dart';
import 'package:client/services/factories/block_factory.dart';
import 'package:client/services/factories/id_factory.dart';

class NoteFactory {
  /// Create a new note with at least one initial block
  static Note create({String title = '', String? folderId}) {
    final now = DateTime.now();
    final noteId = IdFactory.generate();

    // Create initial block
    final initialBlock = BlockFactory.create(
      noteId: noteId,
      content: '',
      order: 0,
    );

    return Note(
      id: noteId,
      title: title,
      folderId: folderId,
      blocks: [initialBlock],
      isSync: 0,
      createdAt: now,
      updatedAt: now,
    );
  }
}
