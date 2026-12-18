import 'package:Cephal/components/bookmark_card.dart';
import 'package:Cephal/editor/blocks/text.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/l10n/app_localizations.dart';

import 'package:material_ui/material_ui.dart';

/// A web bookmark inside a note (FR-3.12): its preview, a button that keeps
/// the page's text as a note (FR-9.8) and one that removes it.
Widget buildBookmark(EditorBlock editorBlock, BuildContext context) {
  final url = editorBlock.node.blockContent.content;
  if (url == null || url.isEmpty) return buildTextField(editorBlock, context);
  final capture = editorBlock.onCapturePage;

  return Padding(
    padding: const EdgeInsets.only(left: 48, top: 4, bottom: 4),
    child: BookmarkCard(
      url: url,
      actions: [
        if (capture != null)
          WebCaptureActions.button(context, () => capture(editorBlock)),
        IconButton(
          icon: const Icon(Icons.delete_outline, size: 19),
          tooltip: AppLocalizations.of(context).delete,
          visualDensity: VisualDensity.compact,
          onPressed: () => editorBlock.onBackSpaceOrDelete(editorBlock),
        ),
      ],
    ),
  );
}
