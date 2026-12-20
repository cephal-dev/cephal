import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/global_capture.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';

/// The settings of the global capture (FR-9.9): the shortcut, whether the
/// system took it, and keeping Cephal in the tray.
class GlobalCaptureSettings extends StatelessWidget {
  const GlobalCaptureSettings({
    super.key,
    required this.capture,
    this.showTitle = true,
  });

  /// False inside the settings page, whose section already says it.
  final bool showTitle;

  final GlobalCapture capture;

  static Future<void> show(BuildContext context) {
    final capture = GlobalCapture.current;
    if (capture == null) return Future.value();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(child: GlobalCaptureSettings(capture: capture)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: capture,
      builder: (context, _) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showTitle)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      l10n.captureMenu,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(
                    l10n.captureIntro,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                _ShortcutSection(
                  capture: capture,
                  shortcut: capture.noteShortcut,
                  title: l10n.captureShortcut,
                  keyPrefix: 'capture',
                  fallbackCommand: capture.fallbackCommand,
                  fallbackHint: l10n.captureCommandHint,
                ),
                if (capture.voiceShortcut != null) ...[
                  const Divider(),
                  _ShortcutSection(
                    capture: capture,
                    shortcut: capture.voiceShortcut!,
                    title: l10n.captureVoiceShortcut,
                    hint: l10n.captureVoiceHint,
                    keyPrefix: 'capture-voice',
                    fallbackCommand: capture.voiceFallbackCommand,
                    fallbackHint: l10n.captureVoiceCommandHint,
                  ),
                ],
                const Divider(),
                SwitchListTile(
                  key: const ValueKey('capture-tray'),
                  value: capture.keepRunning,
                  onChanged: capture.setKeepRunning,
                  title: Text(l10n.captureTray),
                  subtitle: Text(l10n.captureTrayHint),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One shortcut: its keys, Change and Default, whether the system took it,
/// and the system's own shortcut to make when it refused.
class _ShortcutSection extends StatelessWidget {
  const _ShortcutSection({
    required this.capture,
    required this.shortcut,
    required this.title,
    required this.keyPrefix,
    required this.fallbackCommand,
    required this.fallbackHint,
    this.hint,
  });

  final GlobalCapture capture;
  final CaptureShortcut shortcut;
  final String title;
  final String? hint;

  /// The keys of its widgets: `capture-shortcut`, `capture-change`…
  final String keyPrefix;
  final String? fallbackCommand;
  final String fallbackHint;

  Future<void> _change(BuildContext context) async {
    final key = await showDialog<HotKey>(
      context: context,
      builder: (_) => const HotKeyRecorderDialog(),
    );
    if (key != null) await capture.setShortcut(shortcut, key);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final (icon, color, text) = switch (shortcut.status) {
      CaptureStatus.ready => (
        Icons.check_circle_outline,
        theme.colorScheme.primary,
        l10n.captureReady,
      ),
      CaptureStatus.failed => (
        Icons.error_outline,
        theme.colorScheme.error,
        l10n.captureFailed,
      ),
      _ => (
        Icons.hourglass_empty,
        theme.colorScheme.onSurfaceVariant,
        l10n.captureRegistering,
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          title: Text(title),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hint != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(hint!),
                  ),
                _KeyCap(
                  key: ValueKey('$keyPrefix-shortcut'),
                  label: GlobalCapture.label(shortcut.hotKey),
                ),
              ],
            ),
          ),
          trailing: Wrap(
            spacing: 4,
            children: [
              if (!shortcut.isDefault)
                TextButton(
                  key: ValueKey('$keyPrefix-reset'),
                  onPressed: () => capture.setShortcut(shortcut, null),
                  child: Text(l10n.captureReset),
                ),
              FilledButton.tonal(
                key: ValueKey('$keyPrefix-change'),
                onPressed: () => _change(context),
                child: Text(l10n.captureChange),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            key: ValueKey('$keyPrefix-status-${shortcut.status.name}'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text,
                      style: theme.textTheme.bodySmall?.copyWith(color: color),
                    ),
                    if (shortcut.status == CaptureStatus.failed &&
                        shortcut.error != null)
                      Text(
                        shortcut.error!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (shortcut.status == CaptureStatus.failed && fallbackCommand != null)
          _CommandFallback(
            key: ValueKey('$keyPrefix-fallback'),
            command: fallbackCommand!,
            hint: fallbackHint,
            copyKey: ValueKey('$keyPrefix-copy-command'),
          ),
      ],
    );
  }
}

/// How to capture anyway when the desktop refuses the shortcut: a shortcut of
/// the system running [command].
class _CommandFallback extends StatelessWidget {
  const _CommandFallback({
    super.key,
    required this.command,
    required this.hint,
    required this.copyKey,
  });

  final String command;
  final String hint;
  final Key copyKey;

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final copied = AppLocalizations.of(context).captureCommandCopied;
    await Clipboard.setData(ClipboardData(text: command));
    messenger?.showSnackBar(SnackBar(content: Text(copied)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(hint, style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsetsDirectional.only(start: 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                    command,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                IconButton(
                  key: copyKey,
                  tooltip: l10n.captureCommandCopy,
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  onPressed: () => _copy(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Waits for a key pressed with Ctrl, Alt or Super / Cmd and returns it as a
/// shortcut; Esc cancels. A key alone is refused: it would be taken from
/// every other app.
class HotKeyRecorderDialog extends StatefulWidget {
  const HotKeyRecorderDialog({super.key});

  @override
  State<HotKeyRecorderDialog> createState() => _HotKeyRecorderDialogState();
}

class _HotKeyRecorderDialogState extends State<HotKeyRecorderDialog> {
  final _focus = FocusNode();

  static final _modifierKeys = {
    for (final modifier in HotKeyModifier.values) ...modifier.physicalKeys,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (_modifierKeys.contains(event.physicalKey)) {
      return KeyEventResult.handled;
    }
    final keyboard = HardwareKeyboard.instance;
    final modifiers = [
      if (keyboard.isControlPressed) HotKeyModifier.control,
      if (keyboard.isAltPressed) HotKeyModifier.alt,
      if (keyboard.isShiftPressed) HotKeyModifier.shift,
      if (keyboard.isMetaPressed) HotKeyModifier.meta,
    ];
    final hasMain = modifiers.any((m) => m != HotKeyModifier.shift);
    if (!hasMain) return KeyEventResult.handled;
    Navigator.of(context).pop(
      HotKey(
        identifier: 'cephal-capture',
        key: event.physicalKey,
        modifiers: modifiers,
      ),
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: AlertDialog(
        title: Text(l10n.captureRecordTitle),
        content: Row(
          children: [
            Icon(
              Icons.keyboard_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(l10n.captureRecordHint)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
        ],
      ),
    );
  }
}
