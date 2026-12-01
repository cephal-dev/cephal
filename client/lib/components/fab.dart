import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/expendable_fab.dart';

import 'package:material_ui/material_ui.dart';

class CephalFab extends StatelessWidget {
  final bool isVisible;
  final VoidCallback onAddNote;
  final VoidCallback onQuickNote;
  final VoidCallback onFromTemplate;
  final VoidCallback onPickImage;
  final VoidCallback onPickPdf;
  final VoidCallback onPickFile;

  const CephalFab({
    super.key,
    required this.isVisible,
    required this.onAddNote,
    required this.onQuickNote,
    required this.onFromTemplate,
    required this.onPickImage,
    required this.onPickPdf,
    required this.onPickFile,
  });

  @override
  Widget build(BuildContext context) {
    if (!isVisible) return const SizedBox.shrink();

    return CephalExpandableFab(
      distance: 140,
      children: [
        ActionButton(
          icon: const Icon(Icons.note_add_outlined),
          onPressed: onAddNote,
          tooltip: AppLocalizations.of(context).newNote,
        ),
        ActionButton(
          icon: const Icon(Icons.bolt),
          onPressed: onQuickNote,
          tooltip: AppLocalizations.of(context).quickNoteInbox,
        ),
        ActionButton(
          key: const ValueKey('fab-template'),
          icon: const Icon(Icons.description_outlined),
          onPressed: onFromTemplate,
          tooltip: AppLocalizations.of(context).newFromTemplate,
        ),
        ActionButton(
          icon: const Icon(Icons.image_outlined),
          onPressed: onPickImage,
          tooltip: AppLocalizations.of(context).addImage,
        ),
        ActionButton(
          icon: const Icon(Icons.picture_as_pdf_outlined),
          onPressed: onPickPdf,
          tooltip: AppLocalizations.of(context).addPdf,
        ),
        ActionButton(
          key: const ValueKey('fab-file'),
          icon: const Icon(Icons.attach_file),
          onPressed: onPickFile,
          tooltip: AppLocalizations.of(context).addFile,
        ),
      ],
    );
  }
}
