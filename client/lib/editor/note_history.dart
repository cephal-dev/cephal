import 'dart:async';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One block as it was at a point of the history.
class BlockSnapshot {
  const BlockSnapshot(this.node, this.type, this.text, {this.parentId});

  /// The block itself, so that a block taken out and brought back keeps its
  /// id and the id of its content (references and links point to them).
  final BlockNode node;
  final BlockType type;
  final String text;

  /// The block it was nested under, or the note (FR-3.28).
  final String? parentId;

  String get id => node.id;
}

/// The blocks of a note at a point of the history, with the caret.
class NoteSnapshot {
  const NoteSnapshot(this.blocks, {this.focusId, this.selection});

  final List<BlockSnapshot> blocks;

  /// The block the caret was in, and where in it.
  final String? focusId;
  final TextSelection? selection;

  NoteSnapshot withBlocks(List<BlockSnapshot> blocks) =>
      NoteSnapshot(blocks, focusId: focusId, selection: selection);
}

/// Undo and redo across the blocks of a note (FR-3.6).
///
/// The editor reports what the note looks like after every change with
/// [record]; the history keeps the states the note was in before each step.
/// Typing in one block is one step until a pause, another block, or
/// [maxGroup]; everything else (Enter, merge, delete, move, paste, a type
/// changed, a replace all) is a step of its own.
class NoteHistory extends ChangeNotifier {
  NoteHistory({
    this.limit = 200,
    this.pause = const Duration(seconds: 1),
    this.maxGroup = const Duration(seconds: 5),
  });

  /// The most steps kept: the oldest go first.
  final int limit;

  /// A pause in typing longer than this starts a new step.
  final Duration pause;

  /// Typing without a pause is cut into steps of at most this long.
  final Duration maxGroup;

  final List<NoteSnapshot> _undo = [];
  final List<NoteSnapshot> _redo = [];

  /// The note as last reported.
  NoteSnapshot? _current;

  /// The block being typed in, while its step is still open.
  String? _typingIn;
  DateTime? _groupStart;
  DateTime? _lastTyped;

  NoteSnapshot? get current => _current;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Starts again from [state], with nothing to undo or redo.
  void reset(NoteSnapshot state) {
    final had = canUndo || canRedo;
    _undo.clear();
    _redo.clear();
    _current = state;
    _closeGroup();
    // A reset comes from an editor being built again (the note reloaded):
    // the buttons are told once that build is over.
    if (had) {
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    }
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// The note is now [state] after a change that is not a step of its own
  /// (a block rewritten from elsewhere, an undo just applied).
  void settle(NoteSnapshot state) => _current = state;

  /// Rewrites the text of every kept state, so that going back never brings
  /// back something that is gone for good (a renamed note's old title).
  void rewrite(String Function(String text) change) {
    List<BlockSnapshot> map(List<BlockSnapshot> blocks) => [
      for (final b in blocks)
        BlockSnapshot(b.node, b.type, change(b.text), parentId: b.parentId),
    ];
    for (final list in [_undo, _redo]) {
      for (var i = 0; i < list.length; i++) {
        list[i] = list[i].withBlocks(map(list[i].blocks));
      }
    }
    final current = _current;
    if (current != null) _current = current.withBlocks(map(current.blocks));
  }

  /// The note is now [state]. Returns true when a new step was kept.
  bool record(NoteSnapshot state, {DateTime? at}) {
    final before = _current;
    _current = state;
    if (before == null) return false;
    final change = _compare(before, state);
    if (!change.changed) {
      // Only the caret moved: a step later starts from where it is now.
      return false;
    }
    final now = at ?? DateTime.now();
    final typed = change.typedIn;
    final sameGroup =
        typed != null &&
        typed == _typingIn &&
        _lastTyped != null &&
        now.difference(_lastTyped!) < pause &&
        now.difference(_groupStart!) < maxGroup;
    final hadRedo = canRedo;
    _redo.clear();
    if (typed != null) {
      _lastTyped = now;
      if (!sameGroup) {
        _typingIn = typed;
        _groupStart = now;
      }
    } else {
      _closeGroup();
    }
    if (sameGroup) {
      if (hadRedo) notifyListeners();
      return false;
    }
    _push(_undo, before);
    notifyListeners();
    return true;
  }

  /// The state to go back to, [now] being the note as it is. Null when there
  /// is nothing to undo.
  NoteSnapshot? undo(NoteSnapshot now) => _move(_undo, _redo, now);

  /// The state to go forward to again. Null when there is nothing to redo.
  NoteSnapshot? redo(NoteSnapshot now) => _move(_redo, _undo, now);

  NoteSnapshot? _move(
    List<NoteSnapshot> from,
    List<NoteSnapshot> to,
    NoteSnapshot now,
  ) {
    if (from.isEmpty) return null;
    _push(to, now);
    final target = from.removeLast();
    _current = target;
    _closeGroup();
    notifyListeners();
    return target;
  }

  void _push(List<NoteSnapshot> list, NoteSnapshot state) {
    list.add(state);
    if (list.length > limit) list.removeAt(0);
  }

  void _closeGroup() {
    _typingIn = null;
    _groupStart = null;
    _lastTyped = null;
  }

  /// Whether [a] and [b] differ, and when the only difference is the text of
  /// one block, which block that is.
  static ({bool changed, String? typedIn}) _compare(
    NoteSnapshot a,
    NoteSnapshot b,
  ) {
    // Only the caret moved.
    if (identical(a.blocks, b.blocks)) return (changed: false, typedIn: null);
    if (a.blocks.length != b.blocks.length) {
      return (changed: true, typedIn: null);
    }
    String? typed;
    var count = 0;
    for (var i = 0; i < a.blocks.length; i++) {
      final x = a.blocks[i];
      final y = b.blocks[i];
      if (identical(x, y)) continue;
      if (x.id != y.id || x.type != y.type || x.parentId != y.parentId) {
        return (changed: true, typedIn: null);
      }
      if (x.text != y.text) {
        count++;
        typed = x.id;
      }
    }
    if (count == 0) return (changed: false, typedIn: null);
    return (changed: true, typedIn: count == 1 ? typed : null);
  }

  /// The block a step from [from] to [to] changed first: the one to put the
  /// caret in. Null when blocks were only taken out.
  static String? firstChange(NoteSnapshot from, NoteSnapshot to) {
    final before = {for (final b in from.blocks) b.id: b};
    for (final b in to.blocks) {
      final old = before[b.id];
      if (old == null ||
          old.type != b.type ||
          old.text != b.text ||
          old.parentId != b.parentId) {
        return b.id;
      }
    }
    // Blocks went: the caret goes to the one before the first that went.
    final kept = {for (final b in to.blocks) b.id};
    String? previous;
    for (final b in from.blocks) {
      if (!kept.contains(b.id)) return previous;
      previous = b.id;
    }
    // Only the order changed: the first block that is not where it was.
    for (var i = 0; i < to.blocks.length && i < from.blocks.length; i++) {
      if (to.blocks[i].id != from.blocks[i].id) return to.blocks[i].id;
    }
    return null;
  }
}
