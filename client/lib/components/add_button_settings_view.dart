import 'dart:io';

import 'package:Cephal/components/add_button_menu.dart';
import 'package:Cephal/components/fab.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/add_button_settings.dart';

import 'package:material_ui/material_ui.dart';

/// The settings of the add button of the home screen (FR-4.5): what a tap
/// and a long press do, the actions of its list, the microphone above it.
class AddButtonSettingsView extends StatelessWidget {
  const AddButtonSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = AddButtonSettings.instance;
    final mouse = Platform.isLinux || Platform.isWindows || Platform.isMacOS;

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final actions = settings.actions;
        final list = settings.longPress == AddButtonLongPress.actions;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading(l10n.addButtonTap),
            RadioGroup<AddButtonTap>(
              groupValue: settings.tap,
              onChanged: (tap) => settings.setTap(tap!),
              child: Column(
                children: [
                  for (final tap in AddButtonTap.values)
                    RadioListTile<AddButtonTap>(
                      key: ValueKey('add-button-tap-${tap.name}'),
                      value: tap,
                      title: Text(CephalFab.tapLabel(l10n, tap)),
                    ),
                ],
              ),
            ),
            heading(
              mouse ? l10n.addButtonLongPressMouse : l10n.addButtonLongPress,
            ),
            RadioGroup<AddButtonLongPress>(
              groupValue: settings.longPress,
              onChanged: (longPress) => settings.setLongPress(longPress!),
              child: Column(
                children: [
                  for (final longPress in AddButtonLongPress.values)
                    RadioListTile<AddButtonLongPress>(
                      key: ValueKey('add-button-long-${longPress.name}'),
                      value: longPress,
                      title: Text(CephalFab.longPressLabel(l10n, longPress)),
                      subtitle:
                          longPress == AddButtonLongPress.actions
                              ? Text(l10n.addButtonListHint)
                              : null,
                    ),
                ],
              ),
            ),
            if (list) ...[
              heading(l10n.addButtonInList),
              for (final action in AddButtonSettings.available())
                SwitchListTile(
                  key: ValueKey('add-button-action-${action.name}'),
                  secondary: Icon(AddButtonMenu.iconOf(action)),
                  title: Text(AddButtonMenu.labelOf(l10n, action)),
                  value: actions.contains(action),
                  // The last one stays: see [AddButtonSettings.setAction].
                  onChanged:
                      actions.length == 1 && actions.contains(action)
                          ? null
                          : (shown) => settings.setAction(action, shown: shown),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  l10n.addButtonInListHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            const Divider(),
            SwitchListTile(
              key: const ValueKey('add-button-microphone'),
              secondary: const Icon(Icons.mic_none),
              title: Text(l10n.addButtonMicrophone),
              subtitle: Text(l10n.addButtonMicrophoneHint),
              value: settings.microphone,
              onChanged: settings.setMicrophone,
            ),
          ],
        );
      },
    );
  }
}
