import 'package:Cephal/components/breadcrumb_item.dart';
import 'package:Cephal/models/block_node.dart';

import 'package:flutter/material.dart';

class Breadcrumb extends StatelessWidget {
  final List<String> items;
  final void Function(int index) onTap;
  final Future<void> Function(int index, BlockNode node)? onDrop;

  const Breadcrumb({
    super.key,
    required this.items,
    required this.onTap,
    this.onDrop,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: List.generate(items.length * 2 - 1, (i) {
          if (i.isOdd) {
            return const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Icon(Icons.chevron_right, size: 18),
            );
          }

          final index = i ~/ 2;
          final isLast = index == items.length - 1;

          return BreadcrumbItem(
            label: items[index],
            isLast: isLast,
            onTap: isLast ? null : () => onTap(index),
            onDrop:
                isLast || onDrop == null
                    ? null
                    : (node) => onDrop!(index, node),
          );
        }),
      ),
    );
  }
}
