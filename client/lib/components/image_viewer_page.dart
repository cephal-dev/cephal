import 'dart:io';

import 'package:Cephal/components/file_rename.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:material_ui/material_ui.dart';

/// An image of the home screen, whole, to zoom with two fingers or the
/// wheel; its name in the bar renames it (#251).
class ImageViewerPage extends StatelessWidget {
  const ImageViewerPage({
    super.key,
    required this.blockId,
    required this.reference,
  });

  final String blockId;
  final String reference;

  static Future<void> open(
    BuildContext context, {
    required String blockId,
    required String reference,
  }) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => ImageViewerPage(blockId: blockId, reference: reference),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: EditableFileTitle(blockId: blockId, reference: reference),
      ),
      body: InteractiveViewer(
        maxScale: 8,
        child: Center(
          child: Image.file(
            File(AttachmentStore.instance.resolve(reference)),
            key: const ValueKey('image-viewer-image'),
            fit: BoxFit.contain,
            errorBuilder:
                (_, __, ___) => Icon(
                  Icons.broken_image_outlined,
                  size: 64,
                  color: scheme.onSurfaceVariant,
                ),
          ),
        ),
      ),
    );
  }
}
