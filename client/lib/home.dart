import 'package:client/components/block_node_tile.dart';
import 'package:client/editor/editor.dart';
import 'package:client/models/block.dart';
import 'package:client/models/block_node.dart';
import 'package:client/services/database/block_content_database.dart';
import 'package:client/services/database/block_database.dart';
import 'package:client/services/factories/block_content_factory.dart';
import 'package:client/services/factories/block_factory.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:client/theme/theme_provider.dart';

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  //List<Block> _blocks = [];
  List<BlockNode> _nodes = [];

  @override
  void initState() {
    super.initState();
    _loadBlocks();
  }

  Future<void> _loadBlocks() async {
    final blocks = await BlockDatabase.instance.listRootBlocks();
    final blockContents = await BlockContentDatabase.instance
        .selectListBlockContent(blocks);
    var nodes = BlockNode.buildRootNodes(blocks, blockContents);
    //setState(() => _blocks = blocks);
    setState(() => _nodes = nodes);
    for (final b in blocks) {
      print("Root block: ${b.id} - parentId: ${b.parentId} - type: ${b.type}");
    }
  }

  Map<K, List<T>> groupBy<T, K>(Iterable<T> list, K Function(T) keyFunction) {
    final map = <K, List<T>>{};
    for (final element in list) {
      final key = keyFunction(element);
      map.putIfAbsent(key, () => []).add(element);
    }
    return map;
  }

  Future<void> _navigateToEditor(
    BuildContext context,
    int order, {
    BlockNode? node,
  }) async {
    final editorNode = node ?? BlockNode.NoteFromScratch(order + 1);

    final BlockNode? returnedNode = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => Editor(node: editorNode)),
    );

    if (returnedNode == null) return;

    setState(() {
      final index = _nodes.indexWhere((n) => n.id == returnedNode.id);

      if (index != -1) {
        // Update existing node
        _nodes[index] = returnedNode;
      } else {
        // New note
        _nodes.insert(order, returnedNode);
      }
    });
  }

  Future<void> _deleteNode(BlockNode node) async {
    await BlockDatabase.instance.deleteBlockWithChildren(node.id);
    setState(() {
      _nodes.removeWhere((n) => n.id == node.id);
    });
  }

  void _showCreateFolderDialog(BuildContext context) {
    final TextEditingController _folderNameController = TextEditingController();

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Create Folder'),
          content: TextField(
            controller: _folderNameController,
            decoration: const InputDecoration(hintText: "Enter folder name"),
          ),
          actions: <Widget>[
            TextButton(
              child: const Text('Cancel'),
              onPressed: () {
                Navigator.of(context).pop();
              },
            ),
            TextButton(
              child: const Text('Create'),
              onPressed: () async {
                if (_folderNameController.text.isNotEmpty) {
                  final folder = BlockFactory.create(type: BlockType.folder);
                  final folderContent = BlockContentFactory.create(
                    content: _folderNameController.text,
                    blockId: folder.id,
                  );
                  BlockDatabase.instance.insertBlock(folder);
                  BlockContentDatabase.instance.insertBlockContent(
                    folderContent,
                    folder,
                  );
                  Navigator.of(context).pop();
                  await _loadBlocks();
                }
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notes'),
        actions: [
          IconButton(
            icon: const Icon(Icons.create_new_folder),
            onPressed: () => _showCreateFolderDialog(context),
            tooltip: 'Create Folder',
          ),
          Consumer<ThemeProvider>(
            builder: (context, themeProvider, child) {
              return IconButton(
                icon: Icon(
                  themeProvider.isDarkMode
                      ? Icons.brightness_7
                      : Icons.brightness_4,
                ),
                onPressed: () => themeProvider.toggleTheme(),
                tooltip: 'Toggle Theme',
              );
            },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(72.0),
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: SearchBar(
              hintText: 'Search notes...',
              leading: Icon(Icons.search),
              onChanged: (query) {
                //_searchNotes(query);
              },
            ),
          ),
        ),
      ),

      body: ListView.builder(
        itemCount: _nodes.length,
        itemBuilder: (context, index) {
          final node = _nodes[index];
          return BlockNodeTile(
            node: node,
            onTap: _navigateToEditor,
            order: index,
            onDelete: () => _deleteNode(node),
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _navigateToEditor(context, _nodes.length),
        tooltip: 'Add Note',
        child: const Icon(Icons.add),
      ),
    );
  }
}
