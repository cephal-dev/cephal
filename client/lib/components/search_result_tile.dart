import 'package:Cephal/components/open_beside_menu.dart';
import 'package:Cephal/models/search_result.dart';

import 'package:material_ui/material_ui.dart';

/// A widget that displays a single search result item.
class SearchResultTile extends StatelessWidget {
  final SearchResult result;
  final VoidCallback onTap;

  /// "Open beside" in the right-click menu (FR-4.12), for results in a note.
  final VoidCallback? onOpenBeside;

  const SearchResultTile({
    required this.result,
    required this.onTap,
    this.onOpenBeside,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final icon = iconForType(result.blockType);
    final isNoteTitle = result.blockType == 'note';

    const notInNote = {'folder', 'document', 'image', 'file', 'webbookmark'};
    return OpenBesideMenu(
      onOpen: onTap,
      onOpenBeside: notInNote.contains(result.blockType) ? null : onOpenBeside,
      child: ListTile(
        leading: Icon(icon, size: 20),
        title: Text(
          result.content,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle:
            isNoteTitle || result.noteTitle.isEmpty
                ? null
                : Text(
                  result.noteTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
        onTap: onTap,
      ),
    );
  }

  /// Returns the appropriate icon for the given block type.
  static IconData iconForType(String type) {
    switch (type) {
      case 'note':
        return Icons.article_outlined;
      case 'heading1':
      case 'heading2':
      case 'heading3':
        return Icons.title;
      case 'listItem':
        return Icons.format_list_bulleted;
      case 'todoItem':
        return Icons.check_box_outline_blank;
      case 'todoDone':
        return Icons.check_box_outlined;
      case 'quote':
        return Icons.format_quote;
      case 'code':
        return Icons.code;
      case 'query':
        return Icons.manage_search;
      case 'folder':
        return Icons.folder;
      case 'document':
        return Icons.picture_as_pdf_outlined;
      case 'image':
        return Icons.image_outlined;
      case 'file':
        return Icons.insert_drive_file_outlined;
      case 'audio':
        return Icons.mic_none;
      default:
        return Icons.notes;
    }
  }
}
