import 'package:Cephal/models/block.dart';

/// What kind of file an attachment is, from its name: the icon of a file
/// block (FR-9.12).
enum FileKind {
  archive,
  audio,
  video,
  image,
  pdf,
  text,
  spreadsheet,
  presentation,
  document,
  code,
  other,
}

/// File names to block types and kinds (FR-9.12).
class FileKinds {
  FileKinds._();

  /// A file this big asks before it is copied into the app.
  static const largeFileBytes = 100 * 1024 * 1024;

  static const imageExtensions = {
    'png',
    'jpg',
    'jpeg',
    'gif',
    'webp',
    'bmp',
    'heic',
  };

  static const _kinds = {
    FileKind.archive: {'zip', '7z', 'rar', 'tar', 'gz', 'tgz', 'bz2', 'xz'},
    FileKind.audio: {'mp3', 'wav', 'ogg', 'oga', 'flac', 'm4a', 'aac', 'opus'},
    FileKind.video: {'mp4', 'mkv', 'mov', 'avi', 'webm', 'm4v'},
    FileKind.image: {...imageExtensions, 'svg', 'tif', 'tiff'},
    FileKind.pdf: {'pdf'},
    FileKind.text: {'txt', 'md', 'markdown', 'rtf', 'log'},
    FileKind.spreadsheet: {'csv', 'tsv', 'xls', 'xlsx', 'ods', 'numbers'},
    FileKind.presentation: {'ppt', 'pptx', 'odp', 'key'},
    FileKind.document: {'doc', 'docx', 'odt', 'pages', 'epub'},
    FileKind.code: {
      'json',
      'xml',
      'yaml',
      'yml',
      'html',
      'htm',
      'css',
      'js',
      'ts',
      'dart',
      'py',
      'go',
      'java',
      'c',
      'cpp',
      'h',
      'rs',
      'sh',
      'sql',
    },
  };

  /// The lower-case extension of [name] without its dot, '' when none.
  static String extensionOf(String name) {
    final base = name.split(RegExp(r'[/\\]')).last;
    final dot = base.lastIndexOf('.');
    return dot <= 0 ? '' : base.substring(dot + 1).toLowerCase();
  }

  static FileKind kindOf(String name) {
    final extension = extensionOf(name);
    for (final MapEntry(:key, :value) in _kinds.entries) {
      if (value.contains(extension)) return key;
    }
    return FileKind.other;
  }

  /// The block a file added to Cephal becomes: an image, a PDF, a WAV
  /// recording, or a file block for anything else.
  static BlockType blockTypeFor(String path) {
    final extension = extensionOf(path);
    if (imageExtensions.contains(extension)) return BlockType.image;
    if (extension == 'pdf') return BlockType.document;
    // A recording made by Cephal (FR-9.7) plays in the note.
    if (extension == 'wav') return BlockType.audio;
    return BlockType.file;
  }
}
