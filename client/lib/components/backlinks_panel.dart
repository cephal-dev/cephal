import 'package:Cephal/models/backlink.dart';
import 'package:Cephal/services/database/link_database.dart';

import 'package:flutter/material.dart';

/// Collapsible list of the blocks in other notes that link to [noteId]
/// (FR-5.8). Hidden when there are none. Tapping an entry opens its note.
class BacklinksPanel extends StatefulWidget {
  final String noteId;
  final void Function(String noteId) onOpenNote;

  const BacklinksPanel({
    super.key,
    required this.noteId,
    required this.onOpenNote,
  });

  @override
  State<BacklinksPanel> createState() => _BacklinksPanelState();
}

class _BacklinksPanelState extends State<BacklinksPanel> {
  late Future<List<Backlink>> _backlinks;

  @override
  void initState() {
    super.initState();
    _backlinks = LinkDatabase.instance.getBacklinks(widget.noteId);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Backlink>>(
      future: _backlinks,
      builder: (context, snapshot) {
        final backlinks = snapshot.data;
        if (backlinks == null || backlinks.isEmpty) {
          return const SizedBox.shrink();
        }

        final theme = Theme.of(context);
        return Material(
          color: theme.colorScheme.surfaceContainerLow,
          child: ExpansionTile(
            title: Text('Backlinks (${backlinks.length})'),
            dense: true,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.35,
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: backlinks.length,
                  itemBuilder: (context, i) => _tile(theme, backlinks, i),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _tile(ThemeData theme, List<Backlink> backlinks, int i) {
    final backlink = backlinks[i];
    final showTitle =
        i == 0 || backlinks[i - 1].sourceNoteId != backlink.sourceNoteId;
    return ListTile(
      dense: true,
      title:
          showTitle
              ? Text(
                backlink.sourceNoteTitle.isEmpty
                    ? 'Untitled'
                    : backlink.sourceNoteTitle,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              )
              : null,
      subtitle: Text(
        backlink.content,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => widget.onOpenNote(backlink.sourceNoteId),
    );
  }
}
