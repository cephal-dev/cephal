import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/editor/blocks/text.dart';
import 'package:Cephal/editor/editor_block.dart';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:any_link_preview/any_link_preview.dart';

Widget buildBookmark(EditorBlock editorBlock, BuildContext context) {
  final url = editorBlock.node.blockContent.content;
  if (url == null || url.isEmpty) return buildTextField(editorBlock, context);

  return Row(
    children: [
      SizedBox(
        width: 48,
        child: Padding(
          padding: EdgeInsets.only(top: 2),
          child: IconButton(
            icon: Icon(Icons.delete),
            onPressed: () => editorBlock.onBackSpaceOrDelete(editorBlock),
          ),
        ),
      ),

      Expanded(
        child: AnyLinkPreview(
          link: url,
          displayDirection: UIDirection.uiDirectionHorizontal,
          showMultimedia: true,
          bodyMaxLines: 10,
          bodyTextOverflow: TextOverflow.ellipsis,
          titleStyle: const TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 15,
          ),
          bodyStyle: const TextStyle(color: Colors.grey, fontSize: 12),
          errorWidget: Container(
            color: Colors.grey[300],
            padding: const EdgeInsets.all(8),
            child: Text(AppLocalizations.of(context).previewUnavailable),
          ),
          cache: const Duration(days: 7),
          borderRadius: 12,
          boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.grey)],
          onTap: () {
            final uri = Uri.tryParse(url);
            if (uri != null)
              launchUrl(uri, mode: LaunchMode.externalApplication);
          },
        ),
      ),
    ],
  );
}
