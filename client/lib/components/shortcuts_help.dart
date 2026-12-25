import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/global_capture.dart';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The keyboard shortcuts (FR-3.19), from the settings menu or Ctrl/Cmd+/.
class ShortcutsHelp extends StatelessWidget {
  const ShortcutsHelp({super.key});

  /// Below this width the keys go above their description.
  static const narrowWidth = 480.0;

  /// Below this shortest side a phone or tablet counts as a phone.
  static const phoneSide = 600.0;

  /// Whether the settings offer the list: not on a phone, which seldom has
  /// a keyboard. A tablet often has one, and Ctrl/Cmd+/ still opens the list
  /// wherever a keyboard is.
  static bool get offered {
    final mobile =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!mobile) return true;
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (view == null) return true;
    return (view.physicalSize / view.devicePixelRatio).shortestSide >=
        phoneSide;
  }

  static Future<void> show(BuildContext context) =>
      showDialog<void>(context: context, builder: (_) => const ShortcutsHelp());

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final cmd = mac ? '⌘' : 'Ctrl';
    final shift = l10n.keyShift;
    final alt = mac ? '⌥' : 'Alt';
    String keys(List<String> parts) => parts.join(' + ');

    final capture = GlobalCapture.current;
    final rows = <(String, String)>[
      (keys([cmd, 'N']), l10n.shortcutNewNote),
      // FR-9.9, as the user set it.
      if (capture != null && capture.desktop)
        (
          GlobalCapture.label(capture.hotKey).replaceAll('+', ' + '),
          l10n.shortcutGlobalCapture,
        ),
      if (capture != null && capture.desktop && capture.voiceShortcut != null)
        (
          GlobalCapture.label(
            capture.voiceShortcut!.hotKey,
          ).replaceAll('+', ' + '),
          l10n.shortcutGlobalVoiceNote,
        ),
      (keys([cmd, 'D']), l10n.shortcutToday),
      (keys([cmd, 'K']), l10n.shortcutGoTo),
      (keys([cmd, 'F']), l10n.shortcutSearch),
      (keys([cmd, 'W']), l10n.shortcutBackHome),
      (keys([cmd, '/']), l10n.shortcutHelp),
      (l10n.keyEnter, l10n.shortcutSplit),
      (l10n.keyBackspace, l10n.shortcutMerge),
      ('Tab  ·  ${keys([shift, 'Tab'])}', l10n.shortcutIndent),
      (keys([cmd, '.']), l10n.shortcutFold),
      (
        '${keys([cmd, shift, '↑ ↓'])}  ·  ${keys([alt, shift, '↑ ↓'])}',
        l10n.shortcutMoveBlock,
      ),
      ('${keys([cmd, 'Z'])}  ·  ${keys([cmd, shift, 'Z'])}', l10n.shortcutUndo),
      (keys([cmd, 'B / I / E']), l10n.shortcutStyles),
      (keys([cmd, shift, 'X / H']), l10n.shortcutStrikeHighlight),
      (
        '${keys(['F11'])}  ·  ${keys([cmd, shift, '⏎'])}',
        l10n.shortcutFocusMode,
      ),
      (keys([cmd]), l10n.shortcutLinkPreview),
      ('${keys([cmd, 'A'])} ×2, ${keys([cmd, 'C'])}', l10n.shortcutSelectAll),
      // The one gesture of the list (FR-4.4).
      (l10n.keySwipeRight, l10n.shortcutParentFolder),
    ];
    final theme = Theme.of(context);
    final keyStyle = theme.textTheme.bodyMedium?.copyWith(
      fontFamily: 'monospace',
      fontWeight: FontWeight.w600,
    );
    return AlertDialog(
      title: Text(l10n.shortcutsTitle),
      content: SizedBox(
        width: 520,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // On a phone the longest keys would take the whole width and
            // leave the descriptions a few pixels (#212): each shortcut
            // then shows its keys above its description.
            if (constraints.maxWidth < narrowWidth) {
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (k, action) in rows)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(k, style: keyStyle),
                            Text(action),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            }
            return SingleChildScrollView(
              child: Table(
                columnWidths: const {0: IntrinsicColumnWidth()},
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  for (final (k, action) in rows)
                    TableRow(
                      children: [
                        Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            0,
                            6,
                            16,
                            6,
                          ),
                          child: Text(k, style: keyStyle),
                        ),
                        Text(action),
                      ],
                    ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }
}
