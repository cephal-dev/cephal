import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/expendable_fab.dart';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The add button of the home screen (FR-4.5). On phones a tap makes a quick
/// note at once, and a long press unfolds the two kinds of note; the rest is
/// offered on desktop only, where a tap unfolds it.
class CephalFab extends StatelessWidget {
  static bool get onPhone =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  final bool isVisible;
  final VoidCallback onAddNote;
  final VoidCallback onQuickNote;
  final VoidCallback onVoiceNote;
  final VoidCallback onFromTemplate;
  final VoidCallback onPickImage;
  final VoidCallback onPickPdf;
  final VoidCallback onPickFile;

  const CephalFab({
    super.key,
    required this.isVisible,
    required this.onAddNote,
    required this.onQuickNote,
    required this.onVoiceNote,
    required this.onFromTemplate,
    required this.onPickImage,
    required this.onPickPdf,
    required this.onPickFile,
  });

  @override
  Widget build(BuildContext context) {
    if (!isVisible) return const SizedBox.shrink();

    return CephalExpandableFab(
      distance: onPhone ? 80 : 140,
      onTap: onPhone ? onQuickNote : null,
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
          key: const ValueKey('fab-voice'),
          icon: const Icon(Icons.mic_none),
          onPressed: onVoiceNote,
          tooltip: AppLocalizations.of(context).voiceNote,
        ),
        if (!onPhone) ...[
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
      ],
    );
  }
}
