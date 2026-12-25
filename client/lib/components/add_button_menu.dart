import 'dart:math';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/add_button_settings.dart';

import 'package:material_ui/material_ui.dart';

/// The list a long press on the add button opens (FR-4.5): the actions
/// kept in the settings, each with its icon and its name, above the button,
/// which closes the list meanwhile.
class AddButtonMenu {
  AddButtonMenu._();

  static IconData iconOf(AddButtonAction action) => switch (action) {
    AddButtonAction.template => Icons.description_outlined,
    AddButtonAction.file => Icons.attach_file,
    AddButtonAction.choosePhoto => Icons.photo_library_outlined,
    AddButtonAction.photo => Icons.photo_camera_outlined,
    AddButtonAction.voiceNote => Icons.mic_none,
    AddButtonAction.folder => Icons.create_new_folder_outlined,
    AddButtonAction.inboxNote => Icons.inbox_outlined,
    AddButtonAction.folderNote => Icons.create_outlined,
  };

  static String labelOf(AppLocalizations l10n, AddButtonAction action) =>
      switch (action) {
        AddButtonAction.template => l10n.addButtonTemplate,
        AddButtonAction.file => l10n.addButtonFile,
        AddButtonAction.choosePhoto => l10n.addButtonChoosePhoto,
        AddButtonAction.photo => l10n.addButtonPhoto,
        AddButtonAction.voiceNote => l10n.voiceNote,
        AddButtonAction.folder => l10n.createFolder,
        AddButtonAction.inboxNote => l10n.addButtonNoteInbox,
        AddButtonAction.folderNote => l10n.addButtonNoteHere,
      };

  /// Shows the list above the button [link] is on, whose bottom is at
  /// [buttonBottom]; returns the action chosen, null when the list was closed.
  static Future<AddButtonAction?> show(
    BuildContext context,
    LayerLink link, {
    required double Function() buttonBottom,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return showGeneralDialog<AddButtonAction>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: scheme.scrim.withValues(alpha: 0.5),
      transitionDuration: const Duration(milliseconds: 180),
      transitionBuilder:
          (context, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
      pageBuilder:
          (context, animation, _) => _List(
            link: link,
            buttonBottom: buttonBottom,
            animation: animation,
          ),
    );
  }
}

class _List extends StatelessWidget {
  const _List({
    required this.link,
    required this.buttonBottom,
    required this.animation,
  });

  final LayerLink link;

  /// How far down the screen the add button ends: the room of the list.
  final double Function() buttonBottom;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final screen = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final actions = AddButtonSettings.instance.actions;
    // Measured in the layout, after the button's own: a rotation moves it.
    return LayoutBuilder(
      builder:
          (context, _) => _list(
            context,
            l10n,
            actions,
            maxWidth: min(screen.width - 32, 360),
            // On a small phone, or one held sideways, the list scrolls.
            maxHeight: max(120, buttonBottom() - top - 8),
          ),
    );
  }

  Widget _list(
    BuildContext context,
    AppLocalizations l10n,
    List<AddButtonAction> actions, {
    required double maxWidth,
    required double maxHeight,
  }) {
    return Align(
      alignment: Alignment.bottomRight,
      child: CompositedTransformFollower(
        link: link,
        targetAnchor: Alignment.bottomRight,
        followerAnchor: Alignment.bottomRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  reverse: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final (i, action) in actions.indexed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SlideTransition(
                            // They rise from the button, the nearest first.
                            position: Tween<Offset>(
                              begin: Offset(0, 0.25 * (actions.length - i)),
                              end: Offset.zero,
                            ).animate(
                              CurvedAnimation(
                                parent: animation,
                                curve: Curves.easeOutCubic,
                              ),
                            ),
                            child: _Entry(
                              key: ValueKey('fab-action-${action.name}'),
                              icon: AddButtonMenu.iconOf(action),
                              label: AddButtonMenu.labelOf(l10n, action),
                              onTap: () => Navigator.pop(context, action),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              FloatingActionButton(
                key: const ValueKey('fab-close'),
                heroTag: null,
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () => Navigator.pop(context),
                child: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One action: its icon and its name in one large button.
class _Entry extends StatelessWidget {
  const _Entry({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      elevation: 2,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: scheme.primary),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    label,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
