import 'dart:convert';

/// Enum for block types
enum BlockType {
  paragraph,
  header1,
  header2, 
  header3,
  bulletList,
  numberedList,
  code,
  quote,
  divider,
  image,
  unknown
}

/// Extension to convert BlockType to/from string
extension BlockTypeExtension on BlockType {
  String get value {
    switch (this) {
      case BlockType.paragraph: return 'paragraph';
      case BlockType.header1: return 'header1';
      case BlockType.header2: return 'header2';
      case BlockType.header3: return 'header3';
      case BlockType.bulletList: return 'bulletList';
      case BlockType.numberedList: return 'numberedList';
      case BlockType.code: return 'code';
      case BlockType.quote: return 'quote';
      case BlockType.divider: return 'divider';
      case BlockType.image: return 'image';
      case BlockType.unknown: return 'unknown';
    }
  }

  static BlockType fromString(String value) {
    switch (value) {
      case 'paragraph': return BlockType.paragraph;
      case 'header1': return BlockType.header1;
      case 'header2': return BlockType.header2;
      case 'header3': return BlockType.header3;
      case 'bulletList': return BlockType.bulletList;
      case 'numberedList': return BlockType.numberedList;
      case 'code': return BlockType.code;
      case 'quote': return BlockType.quote;
      case 'divider': return BlockType.divider;
      case 'image': return BlockType.image;
      default: return BlockType.unknown;
    }
  }
}

/// Block model representing a single content block
class Block {
  String id;
  BlockType type;
  String content;
  int order;
  Map<String, dynamic>? metadata; // For additional block-specific data

  Block({
    required this.id,
    required this.type,
    required this.content,
    required this.order,
    this.metadata,
  });

  /// Convert block to JSON
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type.value,
      'content': content,
      'order': order,
      if (metadata != null) 'metadata': metadata,
    };
  }

  /// Create block from JSON
  factory Block.fromJson(Map<String, dynamic> json) {
    return Block(
      id: json['id'] as String,
      type: BlockTypeExtension.fromString(json['type'] as String),
      content: json['content'] as String,
      order: json['order'] as int,
      metadata: json['metadata'] as Map<String, dynamic>?,
    );
  }

  /// Convert blocks to JSON string for DB storage
  static String blocksToJsonString(List<Block> blocks) {
    final List<Map<String, dynamic>> blocksJson = blocks.map((block) => block.toJson()).toList();
    return jsonEncode(blocksJson);
  }

  /// Parse blocks from JSON string from DB
  static List<Block> blocksFromJsonString(String jsonString) {
    try {
      if (jsonString.isEmpty) return [];
      final List<dynamic> blocksJson = jsonDecode(jsonString);
      return blocksJson.map((json) => Block.fromJson(json)).toList();
    } catch (e) {
      return [];
    }
  }

  /// Convert blocks to plain text (for backward compatibility and search)
  static String blocksToPlainText(List<Block> blocks) {
    final buffer = StringBuffer();
    for (final block in blocks) {
      switch (block.type) {
        case BlockType.header1:
          buffer.writeln('# ${block.content}');
          break;
        case BlockType.header2:
          buffer.writeln('## ${block.content}');
          break;
        case BlockType.header3:
          buffer.writeln('### ${block.content}');
          break;
        case BlockType.bulletList:
          buffer.writeln('- ${block.content}');
          break;
        case BlockType.numberedList:
          buffer.writeln('1. ${block.content}');
          break;
        case BlockType.code:
          buffer.writeln('```\n${block.content}\n```');
          break;
        case BlockType.quote:
          buffer.writeln('> ${block.content}');
          break;
        case BlockType.divider:
          buffer.writeln('---');
          break;
        case BlockType.image:
          buffer.writeln('![${block.metadata?['alt'] ?? ''}](${block.content})');
          break;
        case BlockType.paragraph:
        case BlockType.unknown:
          buffer.writeln(block.content);
          break;
      }
      buffer.writeln(); // Add spacing between blocks
    }
    return buffer.toString().trim();
  }

  /// Convert plain text to blocks (for backward compatibility)
  static List<Block> plainTextToBlocks(String text) {
    if (text.isEmpty) {
      return [Block(
        id: 'block_${DateTime.now().millisecondsSinceEpoch}',
        type: BlockType.paragraph,
        content: '',
        order: 0,
      )];
    }

    final lines = text.split('\n');
    final blocks = <Block>[];
    int order = 0;

    for (final line in lines) {
      if (line.isEmpty) continue;

      BlockType type = BlockType.paragraph;
      String content = line;

      if (line.startsWith('# ')) {
        type = BlockType.header1;
        content = line.substring(2).trim();
      } else if (line.startsWith('## ')) {
        type = BlockType.header2;
        content = line.substring(3).trim();
      } else if (line.startsWith('### ')) {
        type = BlockType.header3;
        content = line.substring(4).trim();
      } else if (line.startsWith('- ')) {
        type = BlockType.bulletList;
        content = line.substring(2).trim();
      } else if (line.startsWith('> ')) {
        type = BlockType.quote;
        content = line.substring(2).trim();
      }

      blocks.add(Block(
        id: 'block_${DateTime.now().millisecondsSinceEpoch}_${order}',
        type: type,
        content: content,
        order: order,
      ));
      order++;
    }

    return blocks.isNotEmpty 
        ? blocks 
        : [Block(
            id: 'block_${DateTime.now().millisecondsSinceEpoch}',
            type: BlockType.paragraph,
            content: '',
            order: 0,
          )];
  }
}