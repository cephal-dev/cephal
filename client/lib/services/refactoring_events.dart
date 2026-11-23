import 'dart:async';

/// Emitted after a refactoring changed notes in the database. An open editor
/// holds its blocks in memory and would save them back over the change, so it
/// listens: it reloads a note that [changed], and closes one that [deleted].
class NotesRefactored {
  /// Notes whose blocks changed.
  final Set<String> changed;

  /// Notes that no longer exist.
  final Set<String> deleted;

  const NotesRefactored({this.changed = const {}, this.deleted = const {}});
}

class RefactoringEvents {
  RefactoringEvents._();

  static final _controller = StreamController<NotesRefactored>.broadcast();

  static Stream<NotesRefactored> get stream => _controller.stream;

  static void emit(NotesRefactored event) => _controller.add(event);
}
