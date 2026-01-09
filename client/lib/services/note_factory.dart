import '../models/note.dart';
import 'id_factory.dart';
import 'block_factory.dart';

class NoteFactory {
  /// Create a new note with at least one initial block
  static Map<String, dynamic> create({String title = '', String? folderId}) {
    final now = DateTime.now();
    final noteId = IdFactory.generate();

    final note = Note(
      id: noteId,
      title: title,
      folderId: folderId,
      createdAt: now,
      updatedAt: now,
    );

    // Create initial block
    final initialBlock = BlockFactory.create(
      noteId: noteId,
      content: '',
      order: 0,
    );

    return {
      'note': note,
      'blocks': [initialBlock],
    };
  }
}
