import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/pdf_viewer_page.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/services/attachment_store.dart';

import 'package:flutter/material.dart';

Widget buildDocument(EditorBlock editorBlock, BuildContext context) {
  final path = editorBlock.node.blockContent.content;

  if (path == null || path.isEmpty) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Center(child: Icon(Icons.picture_as_pdf, size: 48)),
    );
  }

  final fileName = path.split('/').last;

  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: InkWell(
      onTap:
          () => PdfViewerPage.open(
            context,
            AttachmentStore.instance.resolve(path),
            fileName,
          ),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(10),
          color: Theme.of(
            context,
          ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        ),
        child: Row(
          children: [
            Icon(Icons.picture_as_pdf, color: Colors.red.shade700, size: 36),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    AppLocalizations.of(context).tapToOpen,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    ),
  );
}
