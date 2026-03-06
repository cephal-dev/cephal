import 'package:any_link_preview/any_link_preview.dart';
import 'package:client/models/block.dart';
import 'package:client/models/block_node.dart';
import 'package:flutter/material.dart';

class BlockNodeTile extends StatelessWidget {
  final BlockNode node;
  final VoidCallback? onDelete;
  final Future<void> Function(BuildContext, int, {BlockNode? node}) onTap;
  final int order;

  const BlockNodeTile({
    super.key,
    required this.node,
    this.onDelete,
    required this.onTap,
    required this.order,
  });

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
                ),
              ),
            ),
          ),
          child: ListTile(
            title: Text(node.blockContent.content ?? ""),
            subtitle: Text(
              "Updated: ${node.updatedAt.day}/${node.updatedAt.month}/${node.updatedAt.year}",
            ),
            onTap: () => onTap(context, order, node: node),
            trailing: IconButton(
              onPressed: onDelete,
              icon: const Icon(Icons.delete),
            ),
          ),
        );
      case BlockType.webbookmark:
        return AnyLinkPreview(
          link: node.blockContent.content!,
          displayDirection: UIDirection.uiDirectionHorizontal,
          showMultimedia: true,
          bodyMaxLines: 10,
          bodyTextOverflow: TextOverflow.ellipsis,
          titleStyle: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 15,
          ),
          bodyStyle: TextStyle(color: Colors.grey, fontSize: 12),
          errorBody: 'Show my custom error body',
          errorTitle: 'Show my custom error title',
          errorWidget: Container(color: Colors.grey[300], child: Text('Oops!')),
          errorImage: "https://google.com/",
          cache: Duration(days: 7),
          backgroundColor: Colors.grey[300],
          borderRadius: 12,
          removeElevation: false,
          // userAgent: 'WhatsApp/2.21.12.21 A',
          boxShadow: [BoxShadow(blurRadius: 3, color: Colors.grey)],
          onTap: () {}, // This disables tap event
        );
      default:
        return Text("");
    }
  }
}
