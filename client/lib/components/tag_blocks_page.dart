import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/tag.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/navigation_service.dart';

import 'package:material_ui/material_ui.dart';

/// The page of a tag (FR-6.4): notes and blocks that carry it or a nested tag,
/// grouped by note. Tapping an entry opens its note.
class TagBlocksPage extends StatelessWidget {
  final String tag;
  final NavigationService navigationService;

  const TagBlocksPage({
    super.key,
    required this.tag,
    required this.navigationService,
  });

  static Future<void> open(
    BuildContext context,
    String tag,
    NavigationService navigationService,
  ) => Navigator.push(
    context,
    MaterialPageRoute(
      builder:
          (_) => TagBlocksPage(tag: tag, navigationService: navigationService),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('#$tag')),
      body: FutureBuilder<List<TaggedBlock>>(
        future: TagDatabase.instance.getBlocksForTag(tag),
        builder: (context, snapshot) {
          final blocks = snapshot.data;
          if (blocks == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (blocks.isEmpty) {
            return Center(
              child: Text(AppLocalizations.of(context).nothingUsesTag),
            );
          }
          return ListView.builder(
            itemCount: blocks.length,
            itemBuilder: (context, i) {
              final block = blocks[i];
              final firstOfNote =
                  i == 0 || blocks[i - 1].noteId != block.noteId;
              return ListTile(
                dense: true,
                title:
                    firstOfNote
                        ? Text(
                          block.noteTitle.isEmpty
                              ? AppLocalizations.of(context).untitled
                              : block.noteTitle,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        )
                        : null,
                subtitle: Text(
                  block.content,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap:
                    () => navigationService.openNoteById(context, block.noteId),
              );
            },
          );
        },
      ),
    );
  }
}
