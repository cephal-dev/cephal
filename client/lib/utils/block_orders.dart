import 'package:Cephal/models/block_node.dart';

/// The `order` of the blocks of a note, kept increasing in list order while
/// changing as few as possible: a move or an insert gives an order between
/// its neighbours to the blocks that need one, the others keep theirs. With
/// sync (design §4.2, §5.7), a block whose order did not change is not
/// written, so a move made on another device is not undone.
class BlockOrders {
  BlockOrders._();

  /// Fixes [nodes] in place; returns the nodes whose order changed.
  static List<BlockNode> normalize(List<BlockNode> nodes) {
    final n = nodes.length;
    if (n == 0) return const [];
    // The longest strictly increasing run of orders keeps its orders.
    final tails = <int>[]; // index of the last node of a run of length i+1
    final previous = List<int>.filled(n, -1);
    for (var i = 0; i < n; i++) {
      final o = nodes[i].order;
      var lo = 0, hi = tails.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (nodes[tails[mid]].order < o) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      // An equal order does not take the place of an earlier block: of
      // blocks with one order (new ones), the first keeps it.
      if (lo < tails.length && nodes[tails[lo]].order == o) continue;
      if (lo > 0) previous[i] = tails[lo - 1];
      if (lo == tails.length) {
        tails.add(i);
      } else {
        tails[lo] = i;
      }
    }
    final kept = List<bool>.filled(n, false);
    for (var i = tails.isEmpty ? -1 : tails.last; i != -1; i = previous[i]) {
      kept[i] = true;
    }

    // The others get orders spread between the kept ones around them.
    final changed = <BlockNode>[];
    var i = 0;
    while (i < n) {
      if (kept[i]) {
        i++;
        continue;
      }
      var j = i;
      while (j < n && !kept[j]) {
        j++;
      }
      final count = j - i;
      final low = i == 0 ? null : nodes[i - 1].order;
      final high = j == n ? null : nodes[j].order;
      for (var k = 0; k < count; k++) {
        final double order;
        if (low != null && high != null) {
          order = low + (high - low) * (k + 1) / (count + 1);
        } else if (low != null) {
          order = low + k + 1;
        } else {
          order = high! - (count - k);
        }
        nodes[i + k].order = order;
        changed.add(nodes[i + k]);
      }
      i = j;
    }
    return changed;
  }
}
