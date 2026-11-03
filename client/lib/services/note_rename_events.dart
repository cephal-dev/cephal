import 'dart:async';

/// Emitted after a note was renamed and every `[[Old]]` link was rewritten in
/// the database. Open editors listen to update the blocks they hold in memory,
/// otherwise saving them would restore the old link text.
class NoteRenamed {
  final String oldTitle;
  final String newTitle;

  const NoteRenamed(this.oldTitle, this.newTitle);
}

class NoteRenameEvents {
  NoteRenameEvents._();

  static final _controller = StreamController<NoteRenamed>.broadcast();

  static Stream<NoteRenamed> get stream => _controller.stream;

  static void emit(NoteRenamed event) => _controller.add(event);
}
