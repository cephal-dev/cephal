import 'package:client/models/block.dart';
import 'package:client/models/block_node.dart';
import 'package:flutter/material.dart';

class BlockNodeTile extends StatelessWidget {
  final BlockNode node;
  final VoidCallback? onDelete;

  const BlockNodeTile({super.key, required this.node, this.onDelete});

  @override
  Widget build(BuildContext context) {
    switch (node.type) {
      case BlockType.folder:
        return ExpansionTile(
          leading: const Icon(Icons.folder),
          title: Text(node.blockContent.content!),
          trailing: IconButton(
            icon: const Icon(Icons.delete),
            onPressed: onDelete,
          ),
        );
      case BlockType.note:
        return Draggable<BlockNode>(
          data: node,
          feedback: Material(
            color: Colors.transparent,
            child: Opacity(
              opacity: 0.85,
              child: SizedBox(
                width: MediaQuery.of(context).size.width * 0.8,
                child: ListTile(
                  title: Text(node.blockContent.content ?? ""),
                  subtitle: Text(
                    "Updated: ${node.updatedAt.day}/${node.updatedAt.month}/${node.updatedAt.year}",
                  ),
                  trailing: IconButton(
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete),
                  ),
                ),
              ),
            ),
          ),
          child: ListTile(
            title: Text(node.blockContent.content ?? ""),
            subtitle: Text(
              "Updated: ${node.updatedAt.day}/${node.updatedAt.month}/${node.updatedAt.year}",
            ),
            trailing: IconButton(
              onPressed: onDelete,
              icon: const Icon(Icons.delete),
            ),
          ),
        );
      case BlockType.paragraph:
        return TextField(
          // TO MAKE THE EDITOR HERE
        );
      default:
        return Text("");
    }
  }
}
