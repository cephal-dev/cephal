import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';

import 'package:material_ui/material_ui.dart';

class BlockTile extends StatelessWidget {
  final Block block;
  final BlockContent blockContent;

  const BlockTile({super.key, required this.block, required this.blockContent});

  @override
  Widget build(BuildContext context) {
    switch (block.type) {
      case BlockType.folder:
        return ExpansionTile(
          leading: const Icon(Icons.folder),
          title: Text(blockContent.content!),
          trailing: IconButton(
            icon: const Icon(Icons.delete),
            onPressed: () => {},
          ),
        );
      default:
        return Text("");
    }
  }
}
