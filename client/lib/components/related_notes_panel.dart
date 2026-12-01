import 'package:Cephal/components/semantic_match_tile.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/semantic/semantic_index.dart';

import 'package:material_ui/material_ui.dart';

/// The notes closest in meaning to [noteId] (FR-7.10), each with its closest
/// passage and how close (FR-7.12). Folded like the backlinks, and hidden
/// when the semantic features are off or nothing is close enough.
class RelatedNotesPanel extends StatefulWidget {
  const RelatedNotesPanel({
    super.key,
    required this.noteId,
    required this.onOpenNote,
    this.index,
  });

  /// The index to ask; [SemanticIndex.instance] when null.
  final SemanticIndex? index;

  final String noteId;
  final void Function(String noteId) onOpenNote;

  @override
  State<RelatedNotesPanel> createState() => _RelatedNotesPanelState();
}

class _RelatedNotesPanelState extends State<RelatedNotesPanel> {
  Future<List<SemanticMatch>>? _related;
  bool _wasEnabled = false;
  bool _wasRunning = false;

  void _load(SemanticIndex index) {
    _related = index.enabled ? index.related(widget.noteId) : null;
  }

  SemanticIndex get _index => widget.index ?? SemanticIndex.instance;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _index, builder: (context, _) => _build());

  Widget _build() {
    final index = _index;
    // Load again when the features are turned on, and once an update ends:
    // this note may have just got its vector.
    final running = index.progress.running;
    if (_related == null && index.enabled ||
        index.enabled != _wasEnabled ||
        (_wasRunning && !running)) {
      _load(index);
    }
    _wasEnabled = index.enabled;
    _wasRunning = running;

    final future = _related;
    if (future == null) return const SizedBox.shrink();
    return FutureBuilder<List<SemanticMatch>>(
      future: future,
      builder: (context, snapshot) {
        final items = snapshot.data;
        if (items == null || items.isEmpty) return const SizedBox.shrink();
        final theme = Theme.of(context);
        return Material(
          key: const ValueKey('related-notes'),
          color: theme.colorScheme.surfaceContainerLow,
          child: ExpansionTile(
            dense: true,
            leading: Icon(
              Icons.auto_awesome_outlined,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            title: Text(
              '${AppLocalizations.of(context).relatedNotes} (${items.length})',
            ),
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.3,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final match in items)
                      SemanticMatchTile(
                        match: match,
                        dense: true,
                        onTap: () => widget.onOpenNote(match.noteId),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
