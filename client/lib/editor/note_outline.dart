import 'package:Cephal/models/block.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:flutter/foundation.dart';

/// One heading of a note, as the outline shows it (FR-4.13).
@immutable
class OutlineHeading {
  const OutlineHeading(this.blockId, this.level, this.text);

  final String blockId;

  /// 1, 2 or 3.
  final int level;

  /// The heading as it reads, without its style markers.
  final String text;

  @override
  bool operator ==(Object other) =>
      other is OutlineHeading &&
      other.blockId == blockId &&
      other.level == level &&
      other.text == text;

  @override
  int get hashCode => Object.hash(blockId, level, text);
}

/// The headings of the note open in the editor and the one being read
/// (FR-4.13). The editor keeps it up to date; the outline panel listens.
class NoteOutline extends ChangeNotifier {
  /// Fewer headings than this make no outline worth showing.
  static const minHeadings = 3;

  List<OutlineHeading> _headings = const [];
  String? _currentId;

  List<OutlineHeading> get headings => _headings;

  /// The heading the reader is under, or null above the first one.
  String? get currentId => _currentId;

  /// Whether the note has enough headings for an outline.
  bool get shown => _headings.length >= minHeadings;

  void update(List<OutlineHeading> headings) {
    if (listEquals(headings, _headings)) return;
    _headings = List.unmodifiable(headings);
    if (_currentId != null && !_headings.any((h) => h.blockId == _currentId)) {
      _currentId = null;
    }
    notifyListeners();
  }

  void setCurrent(String? id) {
    if (id == _currentId) return;
    _currentId = id;
    notifyListeners();
  }

  /// The level of a heading block, or null for any other type.
  static int? levelOf(BlockType type) => switch (type) {
    BlockType.heading1 => 1,
    BlockType.heading2 => 2,
    BlockType.heading3 => 3,
    _ => null,
  };

  /// The headings among [blocks] (id, type, text), in order. The first block
  /// is the title of the note, never part of its outline. Empty headings are
  /// left out.
  static List<OutlineHeading> headingsOf(
    Iterable<(String id, BlockType type, String text)> blocks,
  ) {
    final result = <OutlineHeading>[];
    var first = true;
    for (final (id, type, text) in blocks) {
      if (first) {
        first = false;
        continue;
      }
      final level = levelOf(type);
      if (level == null) continue;
      final plain = InlineStyles.plain(text).trim();
      if (plain.isEmpty) continue;
      result.add(OutlineHeading(id, level, plain));
    }
    return result;
  }

  /// The heading of [headings] that a link names (FR-5.15): the same text,
  /// ignoring case, spaces around it and style markers. The first one wins.
  static OutlineHeading? find(List<OutlineHeading> headings, String wanted) {
    final key = normalize(wanted);
    for (final h in headings) {
      if (normalize(h.text) == key) return h;
    }
    return null;
  }

  static String normalize(String heading) =>
      InlineStyles.plain(
        heading,
      ).trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
}
