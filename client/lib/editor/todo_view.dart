import 'package:Cephal/models/block.dart';
import 'package:flutter/foundation.dart';

/// How a list of to-dos shows its ticked ones (FR-3.32), kept on its
/// `todoList` block in the internal property `todo_view`.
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

  bool get filters => hideDone || doneLast;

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

bool _isTodo(BlockType type) =>
    type == BlockType.todoItem || type == BlockType.todoDone;

/// A note's blocks, in document order, with every run of to-dos that follow
/// each other under the same parent held by one `todoList` block (FR-3.32):
/// a list block is made around a to-do that has none, two lists that meet
/// become one (the first one stays), a block that is not a to-do leaves its
/// list (the to-dos after it get a list of their own, with the same view),
/// and a list left empty goes.
///
/// [setParent] is called for every block; [newList] makes a list block
/// under a parent for a run that starts with [first], after [from] when it
/// takes the place of part of one.
/// [isTodo] says false for the title. The order of the other blocks is kept.
List<T> arrangeTodoLists<T extends Object>(
  List<T> blocks, {
  required String root,
  required String Function(T) id,
  required String Function(T) parent,
  required BlockType Function(T) type,
  required bool Function(T) isTodo,
  required void Function(T, String) setParent,
  required T Function(String parent, T first, T? from) newList,
}) {
  final children = <String, List<T>>{};
  for (final b in blocks) {
    (children[parent(b)] ??= []).add(b);
  }
  final out = <T>[];
  final used = <T>{};

  void emit(String parentId) {
    // The blocks at this level, the lists opened: (block, list it was in).
    final level = <(T, T?)>[];
    void open(List<T> kids, T? from) {
      for (final k in kids) {
        if (type(k) == BlockType.todoList) {
          open(children[id(k)] ?? const [], k);
        } else {
          level.add((k, from));
        }
      }
    }

    open(children[parentId] ?? const [], null);
    var i = 0;
    while (i < level.length) {
      final block = level[i].$1;
      if (!isTodo(block)) {
        setParent(block, parentId);
        out.add(block);
        emit(id(block));
        i++;
        continue;
      }
      var end = i;
      while (end < level.length && isTodo(level[end].$1)) {
        end++;
      }
      final run = level.sublist(i, end);
      final lists = [
        for (final r in run)
          if (r.$2 case final l?) l,
      ];
      final list =
          lists.where((l) => !used.contains(l)).firstOrNull ??
          newList(parentId, run.first.$1, lists.firstOrNull);
      used.add(list);
      setParent(list, parentId);
      out.add(list);
      for (final (item, _) in run) {
        setParent(item, id(list));
        out.add(item);
        emit(id(item));
      }
      i = end;
    }
  }

  emit(root);
  return out;
}

/// The blocks of one list, under its `todoList` block (each item followed by
/// what is nested in it), with the ticked items after the others. An item
/// ticked with one still to do under it counts as not done. The order is
/// otherwise kept.
List<T> withDoneLast<T>(
  List<T> items, {
  required int Function(T) depth,
  required BlockType Function(T) type,
}) {
  if (items.isEmpty) return items;
  final top = depth(items.first);
  final open = <T>[];
  final done = <T>[];
  var i = 0;
  while (i < items.length) {
    var end = i + 1;
    while (end < items.length && depth(items[end]) > top) {
      end++;
    }
    final subtree = items.sublist(i, end);
    final finished =
        type(subtree.first) == BlockType.todoDone &&
        !subtree.any((b) => type(b) == BlockType.todoItem);
    (finished ? done : open).addAll(subtree);
    i = end;
  }
  return [...open, ...done];
}

/// What the bar above a list draws (FR-3.32); set by the editor.
class TodoListInfo {
  TodoListInfo({
    required this.view,
    required this.done,
    required this.hidden,
    required this.onChanged,
    required this.hovered,
    required this.caret,
  });

  final TodoView view;

  /// Ticked items of the list, and how many of them are hidden.
  final int done;
  final int hidden;

  final ValueChanged<TodoView> onChanged;

  /// The list under the mouse, and the one holding the caret.
  final ValueListenable<String?> hovered;
  final ValueListenable<String?> caret;
}

/// Whether [type] is a to-do item (checked or not).
bool isTodoType(BlockType type) => _isTodo(type);
