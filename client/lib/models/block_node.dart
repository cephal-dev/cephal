import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/services/factories/id_factory.dart';

class BlockNode {
  final String id;
  String? parentId;
  BlockType type;

  /// The stored name of an unknown type (`Block.rawType`).
  String? rawType;
  double order;

  final BlockContent blockContent;
  List<BlockNode>? children;

  DateTime createdAt;
  DateTime updatedAt;

  BlockNode({
    required this.id,
    required this.parentId,
    required this.type,
    this.rawType,
    required this.order,
    required this.blockContent,
    required this.children,
    required this.createdAt,
    required this.updatedAt,
  });

  factory BlockNode.paragraphFromScratch(int order) {
    String id = IdFactory.generate();
    return BlockNode(
      id: id,
      parentId: null,
      type: BlockType.paragraph,
      order: order.toDouble(),
      blockContent: BlockContent(
        id: IdFactory.generate(),
        blockId: id,
        content: null,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
      children: [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  factory BlockNode.heading1FromScratch(int order) {
    String id = IdFactory.generate();
    return BlockNode(
      id: id,
      parentId: null,
      type: BlockType.heading1,
      order: order.toDouble(),
      blockContent: BlockContent(
        id: IdFactory.generate(),
        blockId: id,
        content: null,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
      children: [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  factory BlockNode.NoteFromScratch(int order, {String? parentId}) {
    String id = IdFactory.generate();
    return BlockNode(
      id: id,
      parentId: parentId,
      type: BlockType.note,
      order: order.toDouble(),
      blockContent: BlockContent(
        id: IdFactory.generate(),
        blockId: id,
        content: null,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
      children: [BlockNode.heading1FromScratch(0)],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  /// True when no block of this note holds any text (spaces only count as
  /// empty): nothing the user would want to keep.
  bool get hasNoText => (children ?? const <BlockNode>[]).every(
    (c) => (c.blockContent.content ?? '').trim().isEmpty,
  );

  factory BlockNode.fromBlockAndContent(
    Block block,
    BlockContent blockContent,
  ) {
    return BlockNode(
      id: block.id,
      parentId: block.parentId,
      type: block.type,
      rawType: block.rawType,
      order: block.order,
      blockContent: blockContent,
      children: null,
      createdAt: block.createdAt,
      updatedAt: block.updatedAt,
    );
  }

  Block toBlock({required String? parentId}) {
    return Block(
      id: id,
      parentId: parentId,
      type: type,
      rawType: type == BlockType.unknown ? rawType : null,
      order: order,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  /// The type as stored (`Block.typeName`).
  String get typeName => typeNameOf(type, rawType);

  static List<BlockNode> buildRootNodes(
    List<Block> blocks,
    List<BlockContent> contents, {
    String? rootParentId,
  }) {
    // Create a map of blockId -> BlockContent
    final contentMap = {
      for (final content in contents) content.blockId: content,
    };

    // Create all nodes first (flat)
    final Map<String, BlockNode> nodeMap = {};

    for (final block in blocks) {
      final content = contentMap[block.id];

      if (content == null) {
        throw Exception('Missing BlockContent for block ${block.id}');
      }

      nodeMap[block.id] = BlockNode.fromBlockAndContent(block, content);
    }

    // Build tree relationships
    final List<BlockNode> roots = [];

    for (final block in blocks) {
      final node = nodeMap[block.id]!;

      if (block.parentId == rootParentId) {
        // Root node (null for home, folderId when inside a folder)
        roots.add(node);
      } else {
        final parent = nodeMap[block.parentId];
        if (parent != null) {
          parent.children ??= [];
          parent.children!.add(node);
        }
      }
    }

    // Optional: sort children by order
    for (final node in nodeMap.values) {
      node.children?.sort((a, b) => a.order.compareTo(b.order));
    }

    // Sort root nodes too
    roots.sort((a, b) => a.order.compareTo(b.order));

    return roots;
  }

  void merge(BlockNode blockNode) {
    blockContent.merge(blockNode.blockContent);
  }
}
