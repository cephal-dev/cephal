import 'package:Cephal/l10n/app_localizations.dart';

import 'package:material_ui/material_ui.dart';

/// The add buttons of the home screen (FR-4.5), the same on phones and
/// desktop:
/// - a tap on the big one opens a new note in the folder shown;
/// - a long press on it, or a right click, a quick note in the Inbox (FR-4.8);
/// - the small microphone above it records a voice note at once (FR-9.7).
///
/// Nothing else: templates are in the bar's menu, images, PDFs and files are
/// added inside a note or dropped on the window.
class CephalFab extends StatelessWidget {
  final bool isVisible;
  final VoidCallback onAddNote;
  final VoidCallback onQuickNote;
  final VoidCallback onVoiceNote;

  const CephalFab({
    super.key,
    required this.isVisible,
    required this.onAddNote,
    required this.onQuickNote,
    required this.onVoiceNote,
  });

  @override
  Widget build(BuildContext context) {
    if (!isVisible) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);

    void quickNote() {
      Feedback.forLongPress(context);
      onQuickNote();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        FloatingActionButton.small(
          key: const ValueKey('fab-voice'),
          heroTag: 'fab-voice',
          tooltip: l10n.voiceNote,
          onPressed: onVoiceNote,
          child: const Icon(Icons.mic_none),
        ),
        const SizedBox(height: 16),
        // The hint shows on hover only: a held finger means "a quick note".
        Tooltip(
          message: l10n.addButtonTooltip,
          triggerMode: TooltipTriggerMode.manual,
          child: GestureDetector(
            onLongPress: quickNote,
            onSecondaryTap: quickNote,
            child: FloatingActionButton(
              key: const ValueKey('fab-add'),
              heroTag: 'fab-add',
              onPressed: onAddNote,
              child: const Icon(Icons.create),
            ),
          ),
        ),
      ],
    );
  }
}
