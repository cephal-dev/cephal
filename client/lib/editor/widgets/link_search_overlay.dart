import 'package:Cephal/l10n/app_localizations.dart';
import 'dart:async';

import 'package:Cephal/models/note_link_suggestion.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/database/block_content_database.dart';

import 'package:flutter/material.dart';

/// Autocomplete overlay shown when the user types [[ in a block.
/// Displays matching notes; selecting one inserts [[Note Title]].
///
/// With semantic search on, notes close in meaning follow in a section of
/// their own (FR-7.11): close to the note being written while nothing is
/// typed, close to the words typed after. They are only suggestions: a link
/// is inserted when one is chosen, never by itself.
class LinkSearchOverlay extends StatefulWidget {
  final String query;
  final String? excludeNoteId;
  final void Function(String noteTitle) onSelect;
  final VoidCallback onDismiss;

  /// The index to ask; [SemanticIndex.instance] when null.
  final SemanticIndex? index;

  const LinkSearchOverlay({
    super.key,
    required this.query,
    required this.onSelect,
    required this.onDismiss,
    this.excludeNoteId,
    this.index,
  });

  @override
  State<LinkSearchOverlay> createState() => _LinkSearchOverlayState();
}

class _LinkSearchOverlayState extends State<LinkSearchOverlay> {
  List<NoteLinkSuggestion> _suggestions = [];
  List<SemanticMatch> _semantic = [];
  Timer? _semanticTimer;

  SemanticIndex get _index => widget.index ?? SemanticIndex.instance;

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

  @override
  void dispose() {
    _semanticTimer?.cancel();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final results = await BlockContentDatabase.instance.searchNotesForLink(
      query,
      excludeNoteId: widget.excludeNoteId,
    );
    if (!mounted || query != widget.query) return;
    setState(() => _suggestions = results);
    _semanticTimer?.cancel();
    if (!_index.enabled) return;
    // The model takes a moment: wait until the typing pauses.
    _semanticTimer = Timer(const Duration(milliseconds: 300), () async {
      final exclude = {
        if (widget.excludeNoteId != null) widget.excludeNoteId!,
        for (final s in results) s.noteId,
      };
      try {
        final found =
            query.trim().isEmpty
                ? widget.excludeNoteId == null
                    ? const <SemanticMatch>[]
                    : await _index.related(widget.excludeNoteId!, limit: 6)
                : await _index.search(query, limit: 4, excludeNoteIds: exclude);
        if (!mounted || query != widget.query) return;
        setState(
          () =>
              _semantic =
                  [
                    for (final m in found)
                      if (!exclude.contains(m.noteId)) m,
                  ].take(4).toList(),
        );
      } catch (e) {
        debugPrint('Semantic link suggestions failed: $e');
      }
    });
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
              _suggestions.isEmpty && _semantic.isEmpty
                  ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      AppLocalizations.of(context).noNotesFound,
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  )
                  : ListView.builder(
                    shrinkWrap: true,
                    itemCount:
                        _suggestions.length +
                        (_semantic.isEmpty ? 0 : _semantic.length + 1),
                    itemBuilder: (context, index) {
                      if (index >= _suggestions.length) {
                        return _semanticRow(index - _suggestions.length);
                      }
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

  /// The heading of the semantic section ([i] 0), then its notes, each with
  /// its closest passage and how close (FR-7.12).
  Widget _semanticRow(int i) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (i == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
        child: Row(
          children: [
            Icon(Icons.auto_awesome_outlined, size: 14, color: scheme.primary),
            const SizedBox(width: 6),
            Text(
              l10n.semanticResultsTitle,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ],
        ),
      );
    }
    final m = _semantic[i - 1];
    final percent = (m.similarity.clamp(0.0, 1.0) * 100).round();
    return ListTile(
      key: ValueKey('semantic-link-${m.noteId}'),
      dense: true,
      leading: Icon(
        Icons.auto_awesome_outlined,
        size: 18,
        color: scheme.primary,
      ),
      title: Text(m.noteTitle, style: const TextStyle(fontSize: 14)),
      subtitle: Text(
        l10n.semanticMatchPassage(m.blockText),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      trailing: Text(
        '$percent %',
        style: Theme.of(context).textTheme.labelSmall,
      ),
      onTap: () => widget.onSelect(m.noteTitle),
    );
  }
}
