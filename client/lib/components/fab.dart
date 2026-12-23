import 'package:Cephal/components/add_button_menu.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/add_button_settings.dart';

import 'package:material_ui/material_ui.dart';

/// The add buttons of the home screen (FR-4.5), the same on phones and
/// desktop. What they do is chosen in the settings ([AddButtonSettings]); as
/// installed:
/// - a tap on the big one opens a new note in the folder shown;
/// - a long press on it, or a right click, opens the list of everything that
///   can be added ([AddButtonMenu]): a folder, a photo, a file, a note in the
///   Inbox (FR-4.8)…;
/// - the small microphone above it records a voice note at once (FR-9.7).
///
/// Each gesture can make either note instead, and the microphone can be left
/// out.
class CephalFab extends StatefulWidget {
  final bool isVisible;

  /// A new note in the folder shown.
  final VoidCallback onAddNote;

  /// A new note in the Inbox.
  final VoidCallback onQuickNote;

  /// The microphone button: a voice note in the Inbox.
  final VoidCallback onVoiceNote;

  /// An action of the list other than the two notes, for the folder shown.
  final void Function(AddButtonAction action) onAction;

  const CephalFab({
    super.key,
    required this.isVisible,
    required this.onAddNote,
    required this.onQuickNote,
    required this.onVoiceNote,
    required this.onAction,
  });

  static String tapLabel(AppLocalizations l10n, AddButtonTap tap) =>
      switch (tap) {
        AddButtonTap.folder => l10n.addButtonNoteHere,
        AddButtonTap.inbox => l10n.addButtonNoteInbox,
      };

  static String longPressLabel(
    AppLocalizations l10n,
    AddButtonLongPress longPress,
  ) => switch (longPress) {
    AddButtonLongPress.folder => l10n.addButtonNoteHere,
    AddButtonLongPress.inbox => l10n.addButtonNoteInbox,
    AddButtonLongPress.actions => l10n.addButtonList,
  };

  @override
  State<CephalFab> createState() => _CephalFabState();
}

class _CephalFabState extends State<CephalFab> {
  /// Ties the list to the button, which the keyboard or a rotation can move.
  final _link = LayerLink();

  AddButtonSettings get _settings => AddButtonSettings.instance;

  void _tap() => switch (_settings.tap) {
    AddButtonTap.folder => widget.onAddNote(),
    AddButtonTap.inbox => widget.onQuickNote(),
  };

  /// The add button is the last thing of this column.
  double _buttonBottom() {
    final box = context.findRenderObject() as RenderBox;
    return box.localToGlobal(Offset(0, box.size.height)).dy;
  }

  Future<void> _longPress() async {
    Feedback.forLongPress(context);
    switch (_settings.longPress) {
      case AddButtonLongPress.folder:
        return widget.onAddNote();
      case AddButtonLongPress.inbox:
        return widget.onQuickNote();
      case AddButtonLongPress.actions:
        final action = await AddButtonMenu.show(
          context,
          _link,
          buttonBottom: _buttonBottom,
        );
        if (action == null || !mounted) return;
        switch (action) {
          case AddButtonAction.folderNote:
            widget.onAddNote();
          case AddButtonAction.inboxNote:
            widget.onQuickNote();
          default:
            widget.onAction(action);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isVisible) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _settings,
      builder:
          (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (_settings.microphone) ...[
                FloatingActionButton.small(
                  key: const ValueKey('fab-voice'),
                  heroTag: 'fab-voice',
                  tooltip: l10n.voiceNote,
                  onPressed: widget.onVoiceNote,
                  child: const Icon(Icons.mic_none),
                ),
                const SizedBox(height: 16),
              ],
              // The hint shows on hover only: a held finger has its own use.
              Tooltip(
                message: l10n.addButtonTooltip(
                  CephalFab.tapLabel(l10n, _settings.tap),
                  CephalFab.longPressLabel(l10n, _settings.longPress),
                ),
                triggerMode: TooltipTriggerMode.manual,
                child: GestureDetector(
                  onLongPress: _longPress,
                  onSecondaryTap: _longPress,
                  child: CompositedTransformTarget(
                    link: _link,
                    child: FloatingActionButton(
                      key: const ValueKey('fab-add'),
                      heroTag: 'fab-add',
                      onPressed: _tap,
                      child: const Icon(Icons.create),
                    ),
                  ),
                ),
              ),
            ],
          ),
    );
  }
}
