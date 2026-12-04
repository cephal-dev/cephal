import 'dart:async';

/// Emitted after an editor saved a note: what lists computed from the notes
/// (query blocks, FR-8.6) shows may have changed.
class NoteSaved {
  const NoteSaved(this.noteId);
  final String noteId;
}

class NoteSavedEvents {
  NoteSavedEvents._();

  static final _controller = StreamController<NoteSaved>.broadcast();

  static Stream<NoteSaved> get stream => _controller.stream;

  static void emit(NoteSaved event) => _controller.add(event);
}
