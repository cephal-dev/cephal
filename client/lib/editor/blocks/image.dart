import 'package:Cephal/components/attachment_presence.dart';
import 'package:Cephal/components/scaled_file_image.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:material_ui/material_ui.dart';

import 'dart:io';

Widget buildImage(EditorBlock editorBlock, BuildContext context) {
  final path = editorBlock.node.blockContent.content;

  if (path == null || path.isEmpty) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Center(child: Icon(Icons.broken_image, size: 48)),
    );
  }

  return AttachmentPresence(
    reference: path,
    builder: (context, state) {
      if (state == AttachmentState.waiting) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: WaitingForSync(),
        );
      }
      return _image(path);
    },
  );
}

Widget _image(String path) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: ScaledFileImage(
        File(AttachmentStore.instance.resolve(path)),
        errorBuilder:
            (ctx, __, ___) => Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(Icons.broken_image, size: 32),
                  const SizedBox(width: 8),
                  Text(AppLocalizations.of(ctx).imageNotFound),
                ],
              ),
            ),
      ),
    ),
  );
}
