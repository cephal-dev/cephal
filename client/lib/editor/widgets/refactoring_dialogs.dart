import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/note_link_suggestion.dart';
import 'package:Cephal/services/database/block_content_database.dart';

import 'package:material_ui/material_ui.dart';

/// The questions a refactoring asks (FR-10.1 to FR-10.4).
class RefactoringDialogs {
  RefactoringDialogs._();

  /// Asks for the title of a new note; null when the user gives up.
  static Future<String?> askTitle(
    BuildContext context, {
    required String heading,
    required String initial,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => _TitleDialog(heading: heading, initial: initial),
    );
  }

  /// Lets the user search for a note; null when they give up.
  static Future<NoteLinkSuggestion?> pickNote(
    BuildContext context, {
    required String heading,
    required String excludeNoteId,
  }) {
    return showDialog<NoteLinkSuggestion>(
      context: context,
      builder: (_) => _NotePicker(heading: heading, excludeId: excludeNoteId),
    );
  }
}

class _TitleDialog extends StatefulWidget {
  final String heading;
  final String initial;

  const _TitleDialog({required this.heading, required this.initial});

  @override
  State<_TitleDialog> createState() => _TitleDialogState();
}

class _TitleDialogState extends State<_TitleDialog> {
  late final TextEditingController _controller = TextEditingController(
      text: widget.initial,
    )
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _controller.text.trim();
    if (title.isNotEmpty) Navigator.pop(context, title);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.heading),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(labelText: l10n.newNoteTitleLabel),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(l10n.create)),
      ],
    );
  }
}

class _NotePicker extends StatefulWidget {
  final String heading;
  final String excludeId;

  const _NotePicker({required this.heading, required this.excludeId});

  @override
  State<_NotePicker> createState() => _NotePickerState();
}

class _NotePickerState extends State<_NotePicker> {
  List<NoteLinkSuggestion> _notes = const [];
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  Future<void> _search(String query) async {
    final request = ++_request;
    final found = await BlockContentDatabase.instance.searchNotesForLink(
      query,
      excludeNoteId: widget.excludeId,
    );
    // A slower, older search must not overwrite a newer one.
    if (mounted && request == _request) setState(() => _notes = found);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.heading),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                hintText: l10n.search,
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: _search,
            ),
            const SizedBox(height: 8),
            Flexible(
              child:
                  _notes.isEmpty
                      ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(l10n.pickNoteEmpty),
                      )
                      : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final note in _notes)
                            ListTile(
                              key: ValueKey('pick-${note.noteId}'),
                              leading: const Icon(Icons.description_outlined),
                              title: Text(
                                note.noteTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.pop(context, note),
                            ),
                        ],
                      ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
      ],
    );
  }
}
