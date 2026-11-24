import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/note_link_suggestion.dart';
import 'package:Cephal/services/database/block_content_database.dart';

import 'package:flutter/material.dart';

/// Autocomplete overlay shown when the user types [[ in a block.
/// Displays matching notes; selecting one inserts [[Note Title]].
class LinkSearchOverlay extends StatefulWidget {
  final String query;
  final String? excludeNoteId;
  final void Function(String noteTitle) onSelect;
  final VoidCallback onDismiss;

  const LinkSearchOverlay({
    super.key,
    required this.query,
    required this.onSelect,
    required this.onDismiss,
    this.excludeNoteId,
  });

  @override
  State<LinkSearchOverlay> createState() => _LinkSearchOverlayState();
}

class _LinkSearchOverlayState extends State<LinkSearchOverlay> {
  List<NoteLinkSuggestion> _suggestions = [];

  @override
  void initState() {
    super.initState();
    _search(widget.query);
  }

  @override
  void didUpdateWidget(LinkSearchOverlay old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _search(widget.query);
  }

  Future<void> _search(String query) async {
    final results = await BlockContentDatabase.instance.searchNotesForLink(
      query,
      excludeNoteId: widget.excludeNoteId,
    );
    if (mounted) setState(() => _suggestions = results);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320, maxHeight: 260),
          child:
              _suggestions.isEmpty
                  ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      AppLocalizations.of(context).noNotesFound,
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  )
                  : ListView.builder(
                    shrinkWrap: true,
                    itemCount: _suggestions.length,
                    itemBuilder: (context, index) {
                      final s = _suggestions[index];
                      return ListTile(
                        leading: Icon(
                          s.aliasOf != null
                              ? Icons.alternate_email
                              : Icons.article_outlined,
                          size: 18,
                        ),
                        title: Text(
                          s.noteTitle,
                          style: const TextStyle(fontSize: 14),
                        ),
                        subtitle:
                            s.aliasOf != null
                                ? Text(
                                  AppLocalizations.of(
                                    context,
                                  ).aliasOf(s.aliasOf!),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey[600],
                                  ),
                                )
                                : s.snippet != null && s.snippet!.isNotEmpty
                                ? Text(
                                  s.snippet!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey[600],
                                  ),
                                )
                                : null,
                        dense: true,
                        onTap: () => widget.onSelect(s.noteTitle),
                      );
                    },
                  ),
        ),
      ),
    );
  }
}
