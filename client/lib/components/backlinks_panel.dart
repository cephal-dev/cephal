import 'package:Cephal/editor/widgets/link_preview.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/backlink.dart';
import 'package:Cephal/services/database/link_database.dart';

import 'package:Cephal/components/open_beside_menu.dart';
import 'package:material_ui/material_ui.dart';

/// Collapsible lists, hidden when empty, of the blocks in other notes that
/// link to [noteId] (FR-5.8) and of those that mention its [noteTitle] without
/// a link (FR-5.9, with a "Link" action). Tapping an entry opens its note.
class BacklinksPanel extends StatefulWidget {
  final String noteId;
  final String noteTitle;

  /// Opens a note, scrolled to [blockId] when given (FR-5.13).
  final void Function(String noteId, {String? blockId}) onOpenNote;

  /// "Open beside" in an entry's right-click menu (FR-4.12).
  final void Function(String noteId, {String? blockId})? onOpenBeside;

  const BacklinksPanel({
    super.key,
    required this.noteId,
    required this.onOpenNote,
    this.onOpenBeside,
    this.noteTitle = '',
  });

  @override
  State<BacklinksPanel> createState() => _BacklinksPanelState();
}

class _BacklinksPanelState extends State<BacklinksPanel> {
  late Future<List<Backlink>> _backlinks;
  late Future<List<Backlink>> _mentions;

  @override
  void initState() {
    super.initState();
    _backlinks = LinkDatabase.instance.getBacklinks(widget.noteId);
    _loadMentions();
  }

  void _loadMentions() {
    _mentions = LinkDatabase.instance.getMentions(
      widget.noteId,
      widget.noteTitle,
    );
  }

  Future<void> _linkMention(Backlink mention) async {
    await LinkDatabase.instance.linkMention(
      mention.sourceBlockId,
      widget.noteTitle,
      noteId: widget.noteId,
    );
    if (!mounted) return;
    setState(() {
      _backlinks = LinkDatabase.instance.getBacklinks(widget.noteId);
      _loadMentions();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _section(AppLocalizations.of(context).backlinks, _backlinks),
        _section(
          AppLocalizations.of(context).unlinkedMentions,
          _mentions,
          canLink: true,
        ),
      ],
    );
  }

  Widget _section(
    String label,
    Future<List<Backlink>> future, {
    bool canLink = false,
  }) {
    return FutureBuilder<List<Backlink>>(
      future: future,
      builder: (context, snapshot) {
        final items = snapshot.data;
        if (items == null || items.isEmpty) return const SizedBox.shrink();

        final theme = Theme.of(context);
        return Material(
          color: theme.colorScheme.surfaceContainerLow,
          child: ExpansionTile(
            title: Text('$label (${items.length})'),
            dense: true,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.3,
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (context, i) => _tile(theme, items, i, canLink),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _tile(ThemeData theme, List<Backlink> backlinks, int i, bool canLink) {
    final backlink = backlinks[i];
    final showTitle =
        i == 0 || backlinks[i - 1].sourceNoteId != backlink.sourceNoteId;
    void open() => widget.onOpenNote(
      backlink.sourceNoteId,
      blockId: backlink.sourceBlockId,
    );
    return LinkPreviewHover(
      target: LinkPreviewTarget.note(
        backlink.sourceNoteId,
        blockId: backlink.sourceBlockId,
      ),
      onOpen: open,
      child: OpenBesideMenu(
        onOpen: open,
        onOpenBeside:
            widget.onOpenBeside == null
                ? null
                : () => widget.onOpenBeside!(
                  backlink.sourceNoteId,
                  blockId: backlink.sourceBlockId,
                ),
        child: _listTile(theme, backlink, showTitle, canLink, open),
      ),
    );
  }

  Widget _listTile(
    ThemeData theme,
    Backlink backlink,
    bool showTitle,
    bool canLink,
    VoidCallback open,
  ) {
    return ListTile(
      dense: true,
      title:
          showTitle
              ? Text(
                backlink.sourceNoteTitle.isEmpty
                    ? AppLocalizations.of(context).untitled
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
      trailing:
          canLink
              ? TextButton(
                onPressed: () => _linkMention(backlink),
                child: Text(AppLocalizations.of(context).link),
              )
              : null,
      onTap: open,
    );
  }
}
