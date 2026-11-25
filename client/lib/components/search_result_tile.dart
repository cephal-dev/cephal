import 'package:Cephal/models/search_result.dart';

import 'package:flutter/material.dart';

/// A widget that displays a single search result item.
class SearchResultTile extends StatelessWidget {
  final SearchResult result;
  final VoidCallback onTap;

  const SearchResultTile({
    required this.result,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final icon = iconForType(result.blockType);
    final isNoteTitle = result.blockType == 'note';

    return ListTile(
      leading: Icon(icon, size: 20),
      title: Text(result.content, maxLines: 2, overflow: TextOverflow.ellipsis),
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
      case 'folder':
        return Icons.folder;
      case 'document':
        return Icons.picture_as_pdf_outlined;
      case 'image':
        return Icons.image_outlined;
      default:
        return Icons.notes;
    }
  }
}
