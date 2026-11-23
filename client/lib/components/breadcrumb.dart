import 'package:Cephal/components/breadcrumb_item.dart';
import 'package:Cephal/components/import_drop_region.dart';
import 'package:Cephal/models/block_node.dart';

import 'package:flutter/material.dart';

class Breadcrumb extends StatelessWidget {
  final List<String> items;
  final void Function(int index) onTap;
  final Future<void> Function(int index, BlockNode node)? onDrop;

  /// The folder an item stands for (null = the root), when Markdown files can
  /// be dropped on the items (FR-11.3).
  final String? Function(int index)? folderIdAt;

  const Breadcrumb({
    super.key,
    required this.items,
    required this.onTap,
    this.onDrop,
    this.folderIdAt,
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

          final item = BreadcrumbItem(
            label: items[index],
            isLast: isLast,
            onTap: isLast ? null : () => onTap(index),
            onDrop:
                isLast || onDrop == null
                    ? null
                    : (node) => onDrop!(index, node),
          );
          // The last item is the folder being shown: it needs no region.
          return isLast || folderIdAt == null
              ? item
              : ImportDropRegion(folderId: folderIdAt!(index), child: item);
        }),
      ),
    );
  }
}
