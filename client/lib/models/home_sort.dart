import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';

/// How the home list is ordered (FR-4.7).
enum HomeSort {
  /// The order the items were put in (the `order` of each block).
  manual,

  /// A to Z, ignoring case and accents.
  title,

  /// Newest first.
  created,

  /// Last changed first: a note counts as changed when one of its blocks is.
  modified;

  static HomeSort fromName(String? name) =>
      HomeSort.values.firstWhere((s) => s.name == name, orElse: () => manual);

  /// [nodes] in this order, and the children of each folder too. Apart from
  /// [manual], folders come before the rest, as in a file manager. [modified]
  /// gives the last change of an item when it is later than its own row.
  List<BlockNode> apply(
    List<BlockNode> nodes, {
    Map<String, DateTime> modifiedAt = const {},
  }) {
    for (final node in nodes) {
      final children = node.children;
      if (children != null && children.isNotEmpty) {
        node.children = apply(children, modifiedAt: modifiedAt);
      }
    }
    // The database already gives the manual order.
    if (this == manual) return nodes;
    final sorted = List<BlockNode>.of(nodes);

    DateTime changed(BlockNode n) {
      final later = modifiedAt[n.id];
      return later != null && later.isAfter(n.updatedAt) ? later : n.updatedAt;
    }

    int byKind(BlockNode a, BlockNode b) {
      final fa = a.type == BlockType.folder ? 0 : 1;
      final fb = b.type == BlockType.folder ? 0 : 1;
      return fa.compareTo(fb);
    }

    int compare(BlockNode a, BlockNode b) => switch (this) {
      manual => a.order.compareTo(b.order),
      title => sortKey(a).compareTo(sortKey(b)),
      created => b.createdAt.compareTo(a.createdAt),
      modified => changed(b).compareTo(changed(a)),
    };

    sorted.sort((a, b) {
      final kind = byKind(a, b);
      if (kind != 0) return kind;
      final c = compare(a, b);
      if (c != 0) return c;
      // Same title or time: the manual order, so the list does not jump
      // (the sort of Dart is not stable).
      final o = a.order.compareTo(b.order);
      return o != 0 ? o : a.id.compareTo(b.id);
    });
    return sorted;
  }

  /// The title of [node] as sorted: lower case, accents taken off, an untitled
  /// note last.
  static String sortKey(BlockNode node) {
    final text = (node.blockContent.content ?? '').trim().split('\n').first;
    if (text.isEmpty) return '\u{10FFFF}';
    return fold(text);
  }

  static const _accents = {
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'å': 'a',
    'æ': 'ae',
    'ç': 'c',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ñ': 'n',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ø': 'o',
    'œ': 'oe',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ý': 'y',
    'ÿ': 'y',
  };

  /// [text] as it is sorted: lower case, accents taken off.
  static String fold(String text) {
    final out = StringBuffer();
    for (final ch in text.toLowerCase().split('')) {
      out.write(_accents[ch] ?? ch);
    }
    return out.toString();
  }
}
