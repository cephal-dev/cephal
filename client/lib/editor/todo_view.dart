import 'package:Cephal/models/block.dart';
import 'package:flutter/foundation.dart';

/// How a note shows its ticked to-dos (FR-3.32), kept on the note in the
/// internal property `todo_view`.
@immutable
class TodoView {
  /// Ticked to-dos are not drawn. They stay in the note.
  final bool hideDone;

  /// A ticked to-do moves to the bottom of its list.
  final bool doneLast;

  const TodoView({this.hideDone = false, this.doneLast = false});

  static const _hide = 'hide';
  static const _bottom = 'bottom';

  factory TodoView.decode(String? value) {
    final parts = value?.split(',') ?? const <String>[];
    return TodoView(
      hideDone: parts.contains(_hide),
      doneLast: parts.contains(_bottom),
    );
  }

  /// Null when there is nothing to keep.
  String? encode() {
    final parts = [if (hideDone) _hide, if (doneLast) _bottom];
    return parts.isEmpty ? null : parts.join(',');
  }

  TodoView copyWith({bool? hideDone, bool? doneLast}) => TodoView(
    hideDone: hideDone ?? this.hideDone,
    doneLast: doneLast ?? this.doneLast,
  );

  @override
  bool operator ==(Object other) =>
      other is TodoView &&
      other.hideDone == hideDone &&
      other.doneLast == doneLast;

  @override
  int get hashCode => Object.hash(hideDone, doneLast);
}

/// What the page's bar needs to know of the open note's to-dos.
class NoteTodos extends ChangeNotifier {
  TodoView _view = const TodoView();
  int _total = 0;
  int _done = 0;

  TodoView get view => _view;
  int get total => _total;
  int get done => _done;

  void update(TodoView view, {required int total, required int done}) {
    if (view == _view && total == _total && done == _done) return;
    _view = view;
    _total = total;
    _done = done;
    notifyListeners();
  }
}

/// [items], a note's blocks in document order, with every ticked to-do moved
/// to the bottom of its list: the to-dos that follow each other under the same
/// parent. A block moves with everything under it, and a ticked to-do that
/// still has an unticked one under it stays where the unticked ones are.
/// The order is otherwise kept.
List<T> withDoneLast<T>(
  List<T> items, {
  required int Function(T) depth,
  required BlockType Function(T) type,
}) {
  bool isTodo(T item) =>
      type(item) == BlockType.todoItem || type(item) == BlockType.todoDone;

  List<T> sorted(int start, int end) {
    final result = <T>[];
    final open = <List<T>>[];
    final done = <List<T>>[];
    void closeList() {
      for (final subtree in [...open, ...done]) {
        result.addAll(subtree);
      }
      open.clear();
      done.clear();
    }

    var i = start;
    while (i < end) {
      final head = items[i];
      var next = i + 1;
      while (next < end && depth(items[next]) > depth(head)) {
        next++;
      }
      final subtree = [head, ...sorted(i + 1, next)];
      if (isTodo(head)) {
        final finished =
            type(head) == BlockType.todoDone &&
            !subtree.any((b) => type(b) == BlockType.todoItem);
        (finished ? done : open).add(subtree);
      } else {
        closeList();
        result.addAll(subtree);
      }
      i = next;
    }
    closeList();
    return result;
  }

  return sorted(0, items.length);
}
