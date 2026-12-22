import 'package:flutter/foundation.dart';

/// An editor that is open somewhere: a note page, or a pane of two notes
/// side by side (FR-4.12).
abstract interface class OpenEditor {
  String get noteId;

  /// Whether it is on screen (its page is the top one).
  bool get isVisible;

  /// Saves what was typed and not saved yet.
  Future<void> saveNow();

  /// Checks the title (FR-2.6) and saves before the editor goes away; false
  /// when the user chose to keep editing.
  Future<bool> saveForLeaving();

  /// Opens [noteId] beside this note (FR-4.12).
  Future<void> openBeside(String noteId, {String? heading, String? blockId});

  /// Shows [blockId] or [heading] of this note.
  Future<void> reveal({String? heading, String? blockId});

  /// Puts [paragraphs], the text of the recording [blockId], in this note
  /// and saves it; false when the note does not hold that recording.
  Future<bool> addTranscript(String blockId, List<String> paragraphs);
}

/// The editors open now, the last one used first.
class OpenEditors {
  OpenEditors._();

  static final List<OpenEditor> _all = [];

  static void add(OpenEditor editor) {
    _all.remove(editor);
    _all.add(editor);
  }

  static void remove(OpenEditor editor) => _all.remove(editor);

  /// The editor was used (a tap, a key): it is the one in front.
  static void used(OpenEditor editor) => add(editor);

  /// The editor in front, if a note is on screen.
  static OpenEditor? get current {
    for (final e in _all.reversed) {
      if (e.isVisible) return e;
    }
    return null;
  }

  @visibleForTesting
  static List<OpenEditor> get all => List.unmodifiable(_all);

  /// Asks every editor to check its title and save before they all close,
  /// the one in front first; false when the user chose to keep editing.
  static Future<bool> saveAllForLeaving() async {
    for (final e in List.of(_all.reversed)) {
      if (!await e.saveForLeaving()) return false;
    }
    return true;
  }

  /// Gives the text of the recording [blockId] to the editor that holds it
  /// (FR-9.7); false when no open note does.
  static Future<bool> addTranscript(
    String blockId,
    List<String> paragraphs,
  ) async {
    for (final e in List.of(_all.reversed)) {
      if (await e.addTranscript(blockId, paragraphs)) return true;
    }
    return false;
  }

  /// Saves every editor: the window is about to close or hide (FR-9.9).
  static Future<void> saveAll() => saveOthers(null);

  /// Saves every editor but [me]: a refactoring is about to change notes
  /// that may be open elsewhere, which reload afterwards and must not lose
  /// what was typed in them.
  static Future<void> saveOthers(OpenEditor? me) async {
    for (final e in List.of(_all)) {
      if (identical(e, me)) continue;
      try {
        await e.saveNow();
      } catch (err) {
        debugPrint('Saving an open editor failed: $err');
      }
    }
  }
}
