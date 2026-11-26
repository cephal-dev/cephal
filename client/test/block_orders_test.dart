import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/utils/block_orders.dart';
import 'package:flutter_test/flutter_test.dart';

List<BlockNode> _nodes(List<double> orders) => [
  for (var i = 0; i < orders.length; i++)
    BlockNode.paragraphFromScratch(0)..order = orders[i],
];

List<double> _orders(List<BlockNode> nodes) => [for (final n in nodes) n.order];

void main() {
  test('increasing orders are left alone', () {
    final nodes = _nodes([0, 1, 5, 7]);
    expect(BlockOrders.normalize(nodes), isEmpty);
    expect(_orders(nodes), [0, 1, 5, 7]);
  });

  test('a moved block alone gets a new order', () {
    final nodes = _nodes([0, 3, 1, 2]); // 3 moved up
    final changed = BlockOrders.normalize(nodes);
    expect(changed, [nodes[1]]);
    expect(_orders(nodes), [0, 0.5, 1, 2]);
  });

  test('blocks with one order: the first keeps it', () {
    final nodes = _nodes([0, 0, 0, 0]);
    BlockOrders.normalize(nodes);
    expect(_orders(nodes), [0, 1, 2, 3]);
  });

  test('an insert between two blocks goes between them', () {
    final nodes = _nodes([0, 1, 1, 2]);
    BlockOrders.normalize(nodes);
    expect(_orders(nodes), [0, 1, 1.5, 2]);
  });
}
